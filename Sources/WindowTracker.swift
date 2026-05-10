import AppKit
import CoreGraphics

/// Lightweight description of an on-screen window. Frames are in Cocoa
/// (bottom-left origin) coordinates so they can be passed straight to
/// NSWindow.setFrame and friends.
struct TrackedWindow: Equatable {
    let windowID: CGWindowID
    let ownerName: String
    let ownerPID: pid_t
    let layer: Int
    /// Frame in Cocoa coordinates (origin bottom-left of primary display).
    let frame: NSRect

    /// Top edge in Cocoa coordinates — i.e. the y value of the title-bar
    /// top, which is where the pet sits when "on" the window.
    var topY: CGFloat { frame.maxY }
}

/// Polls CGWindowListCopyWindowInfo for non-Dock on-screen windows.
/// Provides Dock-frame helpers and a list of jumpable windows. Screen
/// recording permission is *not* required because we never read window
/// titles or pixel content — only owner name + bounds + layer.
final class WindowTracker {

    /// Cocoa-y of the bottom of the primary display (== 0). Used for
    /// converting Quartz-y (top-down) to Cocoa-y (bottom-up).
    static var primaryHeight: CGFloat {
        // The main screen with origin at (0, 0) is the primary display.
        for s in NSScreen.screens where s.frame.origin == .zero {
            return s.frame.height
        }
        return NSScreen.main?.frame.height ?? 1080
    }

    /// Convert a CGRect in Quartz coords to NSRect in Cocoa coords.
    static func quartzToCocoa(_ q: CGRect) -> NSRect {
        return Geometry.quartzToCocoa(q, primaryHeight: primaryHeight)
    }

    /// All on-screen windows from any process, with their frames in
    /// Cocoa coords. Sorted from frontmost to backmost (lower layer ==
    /// further forward).
    func enumerate() -> [TrackedWindow] {
        let opts: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(opts, kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        var out: [TrackedWindow] = []
        for entry in list {
            guard let owner = entry[kCGWindowOwnerName as String] as? String,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let pid = entry[kCGWindowOwnerPID as String] as? Int32,
                  let id = entry[kCGWindowNumber as String] as? CGWindowID,
                  let boundsDict = entry[kCGWindowBounds as String] as? [String: CGFloat] else {
                continue
            }
            let q = CGRect(
                x: boundsDict["X"] ?? 0,
                y: boundsDict["Y"] ?? 0,
                width: boundsDict["Width"] ?? 0,
                height: boundsDict["Height"] ?? 0)
            let cocoa = Self.quartzToCocoa(q)
            out.append(TrackedWindow(windowID: id,
                                     ownerName: owner,
                                     ownerPID: pid,
                                     layer: layer,
                                     frame: cocoa))
        }
        out.sort { $0.layer < $1.layer }
        return out
    }

    /// The screen the menu bar lives on, which is also where the Dock
    /// lives. We use this rather than NSScreen.main because the latter
    /// follows the cursor across displays — that would cause the pet
    /// to teleport between screens whenever the mouse moves.
    static var menuBarScreen: NSScreen? {
        return NSScreen.screens.first(where: { $0.frame.origin == .zero })
            ?? NSScreen.main
    }

    /// The Dock area's frame in Cocoa coordinates (top edge is where
    /// the pet walks). Derived from NSScreen.visibleFrame, since on
    /// modern macOS the visible Dock bar isn't reliably enumerated by
    /// CGWindowListCopyWindowInfo. Returns nil if the Dock is not
    /// claiming a visible strip (e.g. it is auto-hidden).
    func dockFrame() -> NSRect? {
        guard let s = Self.menuBarScreen else { return nil }
        return Geometry.dockArea(fullFrame: s.frame, visibleFrame: s.visibleFrame)
    }

    /// Windows that are reasonable jump targets: not our own pet window,
    /// not the Dock, not menu bar, not tiny tooltips. Sorted frontmost
    /// (lowest layer) first.
    func jumpableWindows() -> [TrackedWindow] {
        return Geometry.jumpableWindows(from: enumerate(),
                                        myPID: ProcessInfo.processInfo.processIdentifier)
    }

    /// Frontmost jumpable window, or nil if none.
    func frontmostJumpable() -> TrackedWindow? {
        jumpableWindows().first
    }
}
