import Foundation
import CoreGraphics

/// Pure helpers used by the controller and tracker. Kept free of any
/// AppKit/NSWindow dependencies so unit tests don't need to spin up
/// a windowing environment.
enum Geometry {

    /// Convert a CGRect from Quartz coordinates (origin top-left of
    /// primary display, +y down) to Cocoa coordinates (origin
    /// bottom-left, +y up).
    static func quartzToCocoa(_ q: CGRect, primaryHeight: CGFloat) -> CGRect {
        return CGRect(x: q.origin.x,
                      y: primaryHeight - q.origin.y - q.size.height,
                      width: q.size.width,
                      height: q.size.height)
    }

    /// Derive the Dock's screen strip from the screen's full frame and
    /// visibleFrame. On modern macOS the actual Dock bar window isn't
    /// reliably enumerated by CGWindowListCopyWindowInfo, but visibleFrame
    /// already excludes its area — the gap between the two is where the
    /// Dock lives. Threshold keeps tiny rounding gaps from being mistaken
    /// for a hidden Dock.
    static func dockArea(fullFrame frame: CGRect,
                         visibleFrame visible: CGRect,
                         threshold: CGFloat = 20) -> CGRect? {
        let bottomGap = visible.minY - frame.minY
        let leftGap = visible.minX - frame.minX
        let rightGap = frame.maxX - visible.maxX
        if bottomGap > threshold {
            return CGRect(x: frame.minX, y: frame.minY,
                          width: frame.width, height: bottomGap)
        }
        if leftGap > threshold {
            return CGRect(x: frame.minX, y: visible.minY,
                          width: leftGap, height: visible.height)
        }
        if rightGap > threshold {
            return CGRect(x: visible.maxX, y: visible.minY,
                          width: rightGap, height: visible.height)
        }
        return nil
    }

    /// Choose the most plausible Dock window from a candidate list
    /// (filtered by ownerName == "Dock"). Used for older macOS releases
    /// where the Dock bar window IS enumerated. Kept for completeness
    /// and unit-tested independently. The Dock owner emits several
    /// windows — the bar itself, drop indicators, hidden helpers — so
    /// we pick the largest one within reasonable bar dimensions.
    static func selectDock(_ dockWindows: [TrackedWindow]) -> TrackedWindow? {
        guard !dockWindows.isEmpty else { return nil }
        let plausibleBars = dockWindows.filter {
            $0.frame.width >= 100 && $0.frame.height >= 30 && $0.frame.height <= 200
        }
        let pool = plausibleBars.isEmpty ? dockWindows : plausibleBars
        return pool.max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    }

    /// Filter a list of all on-screen windows down to those that the
    /// pet can usefully perch on. Excludes our own process, system UI
    /// owners, and tiny/popup windows.
    static func jumpableWindows(from all: [TrackedWindow], myPID: pid_t) -> [TrackedWindow] {
        let excludedOwners: Set<String> = [
            "Dock", "Window Server", "WindowManager", "Notification Center",
            "Control Center", "SystemUIServer"
        ]
        return all.filter { w in
            w.ownerPID != myPID
                && w.layer == 0
                && w.frame.width >= 200
                && w.frame.height >= 80
                && !excludedOwners.contains(w.ownerName)
        }
    }

    /// Find the topmost window under a point. `windows` is expected to
    /// be sorted frontmost-first (lower layer first).
    static func windowUnder(point: CGPoint, in windows: [TrackedWindow], inset: CGFloat = -10) -> TrackedWindow? {
        for w in windows {
            if w.frame.insetBy(dx: inset, dy: inset).contains(point) {
                return w
            }
        }
        return nil
    }

    /// Parametric position along a jump arc.
    /// - parameter t: progress 0...1.
    /// - returns: (linearly-interpolated baseline point, vertical arc offset).
    static func jumpPosition(start: CGPoint, end: CGPoint, peakHeight: CGFloat, t: CGFloat) -> (point: CGPoint, hopOffset: CGFloat) {
        let clamped = max(0, min(1, t))
        let baseX = start.x + (end.x - start.x) * clamped
        let baseY = start.y + (end.y - start.y) * clamped
        let arc = sin(.pi * clamped) * peakHeight
        return (CGPoint(x: baseX, y: baseY), arc)
    }

    /// Pick a duration for a jump that scales with euclidean distance,
    /// clamped to a sensible band so very short hops aren't instant and
    /// very long ones aren't sluggish.
    static func jumpDuration(start: CGPoint, end: CGPoint, speedMultiplier: Double = 1.0) -> CGFloat {
        let dx = end.x - start.x, dy = end.y - start.y
        let dist = sqrt(dx*dx + dy*dy)
        let raw = max(0.4, min(1.2, 0.4 + dist / 600))
        return raw / max(0.5, CGFloat(speedMultiplier))
    }

    /// Clamp a desired x to valid walking range within a frame, leaving
    /// `pad` so the sprite doesn't hang off the edge.
    static func clampWalkX(desired: CGFloat, in frame: CGRect, pad: CGFloat = 30) -> CGFloat {
        return max(frame.minX + pad, min(frame.maxX - pad, desired))
    }

    // MARK: - Jump phase classification

    /// The four discrete phases of a jump, plus a terminal "done" state.
    /// PetController plays a different pose during each one.
    enum JumpPhase: Equatable {
        case alert     // upright, noticed the target
        case crouch    // legs loaded, about to spring
        case arc       // mid-air, parabolic flight
        case land      // touched down, paws splayed briefly
        case done      // sequence complete; controller should fire post-action
    }

    /// Classify how far through a jump sequence we are based on the
    /// total elapsed time since `beginJump`. `arcT` is the 0..1
    /// progress through the arc segment specifically (only meaningful
    /// when `phase == .arc`; clamped to [0, 1]).
    static func jumpPhase(elapsed: CGFloat,
                          alertDuration: CGFloat,
                          crouchDuration: CGFloat,
                          arcDuration: CGFloat,
                          landDuration: CGFloat) -> (phase: JumpPhase, arcT: CGFloat) {
        if elapsed < alertDuration {
            return (.alert, 0)
        }
        let preEnd = alertDuration + crouchDuration
        if elapsed < preEnd {
            return (.crouch, 0)
        }
        let arcEnd = preEnd + arcDuration
        if elapsed < arcEnd {
            let raw = (elapsed - preEnd) / arcDuration
            let t = max(0, min(1, raw))
            return (.arc, t)
        }
        let totalEnd = arcEnd + landDuration
        if elapsed < totalEnd {
            return (.land, 1)
        }
        return (.done, 1)
    }

    // MARK: - Drag-drop classification

    /// What should happen when the user releases Mega while dragging.
    enum DragDropTarget: Equatable {
        case dock(landing: CGPoint)                         // recall to dock at this point
        case window(id: CGWindowID, landing: CGPoint)       // perch on this window
        case freeDrift                                       // no valid target — drift home
    }

    /// Classify a drag-release point against the current dock + window
    /// layout. The inset values match `endDrag`'s tolerance: dock
    /// catches anything within 8px of its rect, windows within 10px.
    static func classifyDragDrop(point: CGPoint,
                                 dockRect: CGRect,
                                 dockTopY: CGFloat,
                                 windows: [TrackedWindow],
                                 dockEdgePad: CGFloat = 30,
                                 windowEdgePad: CGFloat = 30) -> DragDropTarget {
        let dockHit = dockRect.insetBy(dx: -8, dy: -8)
        if dockHit.contains(point) {
            let landX = max(dockRect.minX + dockEdgePad,
                            min(dockRect.maxX - dockEdgePad, point.x))
            return .dock(landing: CGPoint(x: landX, y: dockTopY))
        }
        if let target = windows.first(where: { $0.frame.insetBy(dx: -10, dy: -10).contains(point) }) {
            let landX = max(target.frame.minX + windowEdgePad,
                            min(target.frame.maxX - windowEdgePad, point.x))
            return .window(id: target.windowID,
                           landing: CGPoint(x: landX, y: target.topY))
        }
        return .freeDrift
    }
}
