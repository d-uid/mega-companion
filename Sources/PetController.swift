import AppKit
import Foundation

/// Top-level behavior mode for the pet.
enum PetMode: Equatable {
    case dockWalking      // strolling along top edge of dock
    case dockSitting      // sitting still on dock
    case dockSleeping     // curled up on dock
    case waking           // yawn → stretch transition out of sleep
    case jumpingToWindow  // 4-phase jump arc to a window
    case onWindow         // perched on a window's title bar
    case jumpingToDock    // 4-phase jump arc back to the dock
    case dragging         // user has the pet by the scruff
}

/// Speed/timing knobs the user can tweak from the settings window.
struct PetSettings {
    var speedMultiplier: Double = 1.0   // 0.5..2.0
    var allowAutoHop: Bool = true       // hop between windows on its own
    var enabled: Bool = true            // master visible/hidden
}

/// Owns the pet window, the view, and the behaviour loop.
final class PetController {

    // MARK: Subsystems
    let view: PetView
    let window: PetWindow
    let windows = WindowTracker()
    var settings = PetSettings()

    // MARK: State
    private(set) var mode: PetMode = .dockSitting

    /// Position in Cocoa coordinates of the pet's "feet" (bottom-center
    /// of the visible sprite). The host window is offset accordingly.
    private var feet: NSPoint = .zero

    private var facing: PetFacing = .right
    private var dockTopY: CGFloat = 0
    private var dockRect: NSRect = .zero

    // walking
    private var walkTargetX: CGFloat = 0
    private var walkSpeed: CGFloat = 80   // px/s

    // jumping — 4 phases per arc
    private var jumpStart: NSPoint = .zero
    private var jumpEnd: NSPoint = .zero
    private var jumpElapsed: CGFloat = 0
    private var jumpArcDuration: CGFloat = 0.8
    private var jumpPeakHeight: CGFloat = 80
    private var postJumpAction: (() -> Void)?
    // Phase durations (constants; modulated by speedMultiplier in beginJump)
    private static let jumpPhaseAlert: CGFloat = 0.18
    private static let jumpPhaseCrouch: CGFloat = 0.10
    private static let jumpPhaseLand: CGFloat = 0.18

    // window perch
    private var perchedWindow: TrackedWindow?
    private var windowMinX: CGFloat = 0
    private var windowMaxX: CGFloat = 0

    // dragging
    private var dragOffset: NSSize = .zero
    private var modeBeforeDrag: PetMode = .dockSitting

    // waking sequence
    private var wakeStage: Int = 0   // 0 = yawn, 1 = stretch, 2 = done
    private var wakeStageStart: TimeInterval = 0

    // sub-pose overlay — temporarily forces an alternate pose without
    // changing the controller's mode. Used for short personality flair
    // like an occasional meow or playful paw raise.
    private var subPose: CatPose? = nil
    private var subPoseUntil: TimeInterval = 0
    private var nextFlairAt: TimeInterval = 0   // when to roll for the next flair

    // sub-timing
    private var poseHoldUntil: TimeInterval = 0
    private var nextHopAt: TimeInterval = 0
    private var lastTick: TimeInterval = 0
    private var nextBlinkAt: TimeInterval = 0
    private var blinkProgress: Double = 1
    private var nextHeadTurnAt: TimeInterval = 0
    private var headTurnTarget: Double = 0

    private var animationTimer: Timer?

    // MARK: Init

    init() {
        let v = PetView()
        let size = v.desiredWindowSize()
        v.frame = NSRect(origin: .zero, size: size)
        view = v
        window = PetWindow(contentView: v)
        wireUpInput()
    }

    private func wireUpInput() {
        view.onClick = { [weak self] in self?.handleClick() }
        view.onDragStart = { [weak self] p in self?.beginDrag(at: p) }
        view.onDragMove  = { [weak self] p in self?.duringDrag(at: p) }
        view.onDragEnd   = { [weak self] p in self?.endDrag(at: p) }
    }

    // MARK: Lifecycle

    func start() {
        refreshDockGeometry()
        if let scrn = WindowTracker.menuBarScreen {
            feet = NSPoint(x: dockRect != .zero ? dockRect.midX : scrn.frame.midX,
                           y: dockTopY > 0 ? dockTopY : scrn.frame.minY + 60)
        }
        applyWindowPosition()
        view.setPose(.sitting, facing: .right)
        mode = .dockSitting
        scheduleNextDockBehavior(comingFromSleep: false)

        window.orderFront(nil)

        animationTimer = Timer.scheduledTimer(withTimeInterval: 1.0/60.0, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.current.add(animationTimer!, forMode: .common)
    }

    func stop() {
        animationTimer?.invalidate()
        animationTimer = nil
        window.orderOut(nil)
    }

    // MARK: Tick

    private func tick() {
        let now = Date.timeIntervalSinceReferenceDate
        let dt = lastTick > 0 ? CGFloat(now - lastTick) : 1.0/60.0
        lastTick = now

        if !settings.enabled {
            window.alphaValue = 0
            return
        } else {
            window.alphaValue = 1
        }

        if Int(now * 4) != Int((now - dt) * 4) {
            refreshDockGeometry()
        }

        switch mode {
        case .dockWalking:    updateDockWalk(dt: dt, now: now)
        case .dockSitting:    updateDockIdle(now: now)
        case .dockSleeping:   updateDockIdle(now: now)
        case .waking:         updateWaking(now: now)
        case .jumpingToWindow:updateJump(dt: dt)
        case .jumpingToDock:  updateJump(dt: dt)
        case .onWindow:       updateOnWindow(dt: dt, now: now)
        case .dragging:       break  // pose + position are driven by drag handlers
        }

        // Random flair while idle on the dock or perched on a window —
        // brief meow or paw-bat to keep the pet feeling alive.
        maybeRollFlair(now: now)

        // If a sub-pose is active, override the mode's pose until it
        // expires. Doesn't apply during dragging (pose is locked there).
        if let sp = subPose {
            if now < subPoseUntil {
                if mode != .dragging {
                    view.setPose(sp, facing: facing)
                }
            } else {
                subPose = nil
            }
        }

        // Animate the renderer's phases.
        let speed = CGFloat(settings.speedMultiplier)
        let dtD = Double(dt)
        view.walkPhase = (view.walkPhase + dtD * 2.5 * Double(speed)).truncatingRemainder(dividingBy: 1.0)
        view.breathPhase = (view.breathPhase + dtD * 0.35).truncatingRemainder(dividingBy: 1.0)
        view.tailPhase = (view.tailPhase + dtD * 0.55).truncatingRemainder(dividingBy: 1.0)

        // Blink: occasional V-curve (open → closed → open).
        if Double(now) >= nextBlinkAt {
            blinkProgress = 0
            nextBlinkAt = Double(now) + Double.random(in: 3.0...7.0)
        }
        if blinkProgress < 1 {
            blinkProgress += dtD * 6
            let p = min(1, blinkProgress)
            view.blinkPhase = abs(p * 2 - 1)
        } else {
            view.blinkPhase = 1
        }

        // Idle head turn (eased)
        view.headTurn += (headTurnTarget - view.headTurn) * 0.05
        if Double(now) >= nextHeadTurnAt {
            headTurnTarget = Double.random(in: -1.0...1.0)
            nextHeadTurnAt = Double(now) + Double.random(in: 2.0...6.0)
        }

        applyWindowPosition()
    }

    // MARK: Window positioning

    private func applyWindowPosition() {
        let pad = PetView.padding
        let s = view.spriteSize
        let ox = feet.x - (s.width * 0.5 + pad)
        let oy = feet.y - pad
        let size = view.desiredWindowSize()
        let frame = NSRect(x: ox, y: oy, width: size.width, height: size.height)
        if window.frame != frame {
            window.setFrame(frame, display: false)
            view.needsDisplay = true
        }
    }

    // MARK: Sub-pose flair

    private func playSubPose(_ pose: CatPose, duration: Double) {
        subPose = pose
        subPoseUntil = Date.timeIntervalSinceReferenceDate + duration
        view.setPose(pose, facing: facing)
    }

    /// Roll the dice on a brief flair animation when the pet is idle.
    /// Plays at most every ~12-30s and only when sitting/perched —
    /// not during transitions, jumps, drags, or sleep.
    private func maybeRollFlair(now: TimeInterval) {
        guard subPose == nil else { return }
        guard now >= nextFlairAt else { return }
        // Schedule the next roll regardless of whether we play one now.
        nextFlairAt = now + Double.random(in: 12.0...30.0)

        switch mode {
        case .dockSitting:
            // 40% paw-up, 25% meow, 20% yawn, 15% nothing.
            // Yawn lives here — only fires while Mega is already
            // sitting still on the dock, so its different sprite shape
            // doesn't look like a position jump.
            let r = Double.random(in: 0..<1)
            if r < 0.40 {
                playSubPose(.pawingUp, duration: 1.6)
            } else if r < 0.65 {
                playSubPose(.meowing, duration: 1.2)
            } else if r < 0.85 {
                playSubPose(.yawning, duration: 1.4)
            }
        case .onWindow:
            // No yawn here (precarious window perch — yawning while
            // narrow looks weird). Just paw-up / meow.
            let r = Double.random(in: 0..<1)
            if r < 0.55 {
                playSubPose(.pawingUp, duration: 1.6)
            } else if r < 0.80 {
                playSubPose(.meowing, duration: 1.2)
            }
        default:
            break
        }
    }

    // MARK: Dock state

    private func refreshDockGeometry() {
        if let r = windows.dockFrame() {
            dockRect = r
            dockTopY = r.maxY
        } else {
            if let s = WindowTracker.menuBarScreen {
                dockRect = NSRect(x: s.frame.minX, y: s.frame.minY, width: s.frame.width, height: 4)
                dockTopY = dockRect.maxY
            }
        }
    }

    private func scheduleNextDockBehavior(comingFromSleep: Bool) {
        let now = Date.timeIntervalSinceReferenceDate

        // Always run the wake-up sequence when transitioning OUT of
        // sleep, before picking the next behavior. updateWaking() will
        // call us again with comingFromSleep=false when it's done.
        if comingFromSleep {
            // Skip yawn here — its sprite (upright, narrow) is shaped
            // very differently from the sleeping curl, which would make
            // Mega visually jump. Go straight to stretch (similar wide
            // horizontal proportions as sleep), then on to next behavior.
            // Yawn shows up later as occasional idle flair.
            mode = .waking
            wakeStage = 0
            wakeStageStart = now
            view.setPose(.stretching, facing: facing)
            return
        }

        let r = Double.random(in: 0..<1)
        if r < 0.55 {
            startDockWalk()
            poseHoldUntil = now + Double.random(in: 6...14)
        } else if r < 0.85 {
            mode = .dockSitting
            view.setPose(.sitting, facing: facing)
            poseHoldUntil = now + Double.random(in: 4...9)
        } else {
            mode = .dockSleeping
            view.setPose(.sleeping, facing: facing)
            poseHoldUntil = now + Double.random(in: 12...30)
        }
    }

    private func startDockWalk() {
        mode = .dockWalking
        view.setPose(.walking, facing: facing)
        walkTargetX = pickRandomDockX()
        feet.y = dockTopY
    }

    private func pickRandomDockX() -> CGFloat {
        let halfW = view.spriteSize.width * 0.5 + 8
        let lo = dockRect.minX + halfW
        let hi = dockRect.maxX - halfW
        guard hi > lo else { return dockRect.midX }
        return CGFloat.random(in: lo...hi)
    }

    private func updateDockWalk(dt: CGFloat, now: TimeInterval) {
        feet.y = dockTopY
        let halfW = view.spriteSize.width * 0.5 + 8
        feet.x = max(dockRect.minX + halfW, min(dockRect.maxX - halfW, feet.x))

        // Defensive: if a sub-pose somehow fires during walking, hold
        // position until it expires. (Today maybeRollFlair excludes
        // .dockWalking, but this guard makes the rule "no movement
        // while a static sub-pose plays" hold uniformly.)
        if subPose != nil {
            view.setPose(.sitting, facing: facing)
            return
        }

        let speed = walkSpeed * CGFloat(settings.speedMultiplier)
        let dx = walkTargetX - feet.x
        if abs(dx) < 1 {
            if now >= poseHoldUntil {
                scheduleNextDockBehavior(comingFromSleep: false)
            } else {
                walkTargetX = pickRandomDockX()
            }
            return
        }
        facing = dx >= 0 ? .right : .left
        view.setPose(.walking, facing: facing)
        let step = min(abs(dx), speed * dt)
        feet.x += copysign(step, dx)
    }

    private func updateDockIdle(now: TimeInterval) {
        feet.y = dockTopY
        if now >= poseHoldUntil {
            // Wake-up animation runs only when leaving the sleeping
            // state, not when leaving plain sitting.
            scheduleNextDockBehavior(comingFromSleep: mode == .dockSleeping)
        }
    }

    private func updateWaking(now: TimeInterval) {
        feet.y = dockTopY
        let elapsed = now - wakeStageStart
        // Single stage: stretch for ~1.6s, then move on. We hold feet
        // perfectly still so the user sees a still-frame stretch — no
        // walking, no drift.
        if elapsed >= 1.6 {
            wakeStage = 2
            scheduleNextDockBehavior(comingFromSleep: false)
        }
    }

    // MARK: Click → jump to window

    func handleClick() {
        switch mode {
        case .dockWalking, .dockSitting, .dockSleeping:
            if let w = windows.frontmostJumpable() {
                jumpTo(window: w)
            } else {
                hopInPlace()
            }
        case .onWindow:
            let candidates = windows.jumpableWindows().filter { $0.windowID != perchedWindow?.windowID }
            if let next = candidates.first ?? windows.frontmostJumpable() {
                jumpTo(window: next)
            } else {
                hopInPlace()
            }
        default:
            break
        }
    }

    private func hopInPlace() {
        beginJump(from: feet, to: feet, peakHeight: 60,
                  mode: mode == .onWindow ? .onWindow : .dockSitting)
    }

    private func jumpTo(window w: TrackedWindow) {
        perchedWindow = w
        let landingX = CGFloat.random(in: (w.frame.minX + 30)...(w.frame.maxX - 30))
        let target = NSPoint(x: landingX, y: w.topY)
        beginJump(from: feet, to: target, peakHeight: 90, mode: .jumpingToWindow)
        let post: () -> Void = { [weak self] in
            guard let self else { return }
            self.mode = .onWindow
            self.windowMinX = w.frame.minX + 30
            self.windowMaxX = w.frame.maxX - 30
            self.walkTargetX = CGFloat.random(in: self.windowMinX...self.windowMaxX)
            self.nextHopAt = Date.timeIntervalSinceReferenceDate + Double.random(in: 6...12)
            self.facing = self.walkTargetX >= self.feet.x ? .right : .left
            self.view.setPose(.walking, facing: self.facing)
        }
        postJumpAction = post
    }

    private func returnToDock() {
        refreshDockGeometry()
        let landingX = CGFloat.random(in: (dockRect.minX + 30)...(dockRect.maxX - 30))
        let target = NSPoint(x: landingX, y: dockTopY)
        beginJump(from: feet, to: target, peakHeight: 90, mode: .jumpingToDock)
        postJumpAction = { [weak self] in
            guard let self else { return }
            self.perchedWindow = nil
            self.scheduleNextDockBehavior(comingFromSleep: false)
        }
    }

    // MARK: Jump arc — 4 phases (alert → crouch → arc → land)

    private func beginJump(from: NSPoint, to: NSPoint, peakHeight: CGFloat, mode: PetMode) {
        jumpStart = from
        jumpEnd = to
        jumpPeakHeight = peakHeight
        let dx = to.x - from.x
        let dy = abs(to.y - from.y)
        let dist = sqrt(dx*dx + dy*dy)
        var arcDur = max(0.4, min(1.2, 0.4 + dist / 600))
        arcDur /= max(0.5, CGFloat(settings.speedMultiplier))
        jumpArcDuration = arcDur
        jumpElapsed = 0
        self.mode = mode
        // Face the destination during the entire sequence.
        facing = dx >= 0 ? .right : .left
        view.setPose(.alert, facing: facing)
        view.hopOffset = 0
        // Position at start while the launch animation plays.
        feet = from
    }

    private func updateJump(dt: CGFloat) {
        jumpElapsed += dt
        let speedScale = max(0.5, CGFloat(settings.speedMultiplier))
        let alertDur = Self.jumpPhaseAlert / speedScale
        let crouchDur = Self.jumpPhaseCrouch / speedScale
        let landDur = Self.jumpPhaseLand / speedScale

        let phaseInfo = Geometry.jumpPhase(
            elapsed: jumpElapsed,
            alertDuration: alertDur,
            crouchDuration: crouchDur,
            arcDuration: jumpArcDuration,
            landDuration: landDur
        )

        switch phaseInfo.phase {
        case .alert:
            feet = jumpStart
            view.hopOffset = 0
            view.setPose(.alert, facing: facing)
        case .crouch:
            feet = jumpStart
            view.hopOffset = 0
            view.setPose(.jumpCrouch, facing: facing)
        case .arc:
            let (pt, hop) = Geometry.jumpPosition(
                start: jumpStart, end: jumpEnd,
                peakHeight: jumpPeakHeight, t: phaseInfo.arcT)
            feet = NSPoint(x: pt.x, y: pt.y)
            view.hopOffset = hop
            view.setPose(.jumping, facing: facing)
        case .land:
            feet = jumpEnd
            view.hopOffset = 0
            view.setPose(.jumpLand, facing: facing)
        case .done:
            feet = jumpEnd
            view.hopOffset = 0
            let action = postJumpAction
            postJumpAction = nil
            action?()
        }
    }

    // MARK: On-window behavior

    private func updateOnWindow(dt: CGFloat, now: TimeInterval) {
        guard let w = perchedWindow else { returnToDock(); return }
        let live = windows.jumpableWindows().first { $0.windowID == w.windowID }
        if live == nil {
            if let next = windows.frontmostJumpable() {
                jumpTo(window: next)
            } else {
                returnToDock()
            }
            return
        }
        let lw = live!
        perchedWindow = lw
        feet.y = lw.topY
        windowMinX = lw.frame.minX + 30
        windowMaxX = lw.frame.maxX - 30
        feet.x = max(windowMinX, min(windowMaxX, feet.x))

        // Static flair pose active — Mega should hold position while
        // the meow/paw-up/etc. plays. Resume walking once the
        // sub-pose timer expires.
        if subPose != nil {
            view.setPose(.sitting, facing: facing)
            return
        }

        let speed = walkSpeed * CGFloat(settings.speedMultiplier)
        let dx = walkTargetX - feet.x
        if abs(dx) < 1 {
            if settings.allowAutoHop && now >= nextHopAt {
                let others = windows.jumpableWindows().filter { $0.windowID != lw.windowID }
                if let next = others.randomElement() {
                    jumpTo(window: next)
                    return
                } else {
                    nextHopAt = now + Double.random(in: 4...10)
                }
            }
            walkTargetX = CGFloat.random(in: windowMinX...windowMaxX)
            return
        }
        facing = dx >= 0 ? .right : .left
        view.setPose(.walking, facing: facing)
        let step = min(abs(dx), speed * dt)
        feet.x += copysign(step, dx)
    }

    // MARK: Drag

    private func beginDrag(at globalPoint: NSPoint) {
        modeBeforeDrag = mode
        mode = .dragging
        // Dropped: any active sub-pose, jump phase, etc. is cancelled.
        subPose = nil
        postJumpAction = nil
        view.setPose(.held, facing: facing)
        view.hopOffset = 0
        dragOffset = NSSize(width: feet.x - globalPoint.x, height: feet.y - globalPoint.y)
    }

    private func duringDrag(at globalPoint: NSPoint) {
        feet = NSPoint(x: globalPoint.x + dragOffset.width,
                       y: globalPoint.y + dragOffset.height)
        // Pose stays .held throughout (set in beginDrag).
    }

    private func endDrag(at globalPoint: NSPoint) {
        refreshDockGeometry()
        let target = Geometry.classifyDragDrop(
            point: globalPoint,
            dockRect: dockRect,
            dockTopY: dockTopY,
            windows: windows.jumpableWindows()
        )

        switch target {
        case .dock(let landing):
            beginJump(from: feet, to: landing, peakHeight: 50, mode: .jumpingToDock)
            postJumpAction = { [weak self] in
                self?.scheduleNextDockBehavior(comingFromSleep: false)
                self?.perchedWindow = nil
            }
        case .window(let id, let landing):
            guard let window = windows.jumpableWindows().first(where: { $0.windowID == id }) else {
                returnToDock()
                return
            }
            perchedWindow = window
            feet = NSPoint(x: landing.x, y: landing.y)
            mode = .onWindow
            windowMinX = window.frame.minX + 30
            windowMaxX = window.frame.maxX - 30
            walkTargetX = feet.x
            nextHopAt = Date.timeIntervalSinceReferenceDate + Double.random(in: 6...12)
            view.setPose(.jumpLand, facing: facing)
            playSubPose(.jumpLand, duration: 0.25)
        case .freeDrift:
            returnToDock()
        }
    }

    // MARK: API for SettingsWindowController

    func sendHome() {
        if mode != .dockWalking && mode != .dockSitting && mode != .dockSleeping {
            returnToDock()
        }
    }
}
