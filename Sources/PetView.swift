import AppKit

/// Backwards-compatible aliases so callers can keep saying `PetPose`.
typealias PetPose = CatPose
typealias PetFacing = CatFacing

/// NSView that hosts the procedural cat. Drawing is delegated to
/// CartoonCat; this view just owns the live `CatState` (which the
/// controller mutates every frame), forwards mouse events, and reports
/// the desired window size.
final class PetView: NSView {

    /// The current animation state. Mutated by PetController.
    var state = CatState()

    var pose: CatPose { state.pose }
    var facing: CatFacing { state.facing }
    var hopOffset: CGFloat {
        get { state.hopOffset }
        set { state.hopOffset = newValue }
    }
    var walkPhase: Double {
        get { state.walkPhase }
        set { state.walkPhase = newValue }
    }
    var breathPhase: Double {
        get { state.breathPhase }
        set { state.breathPhase = newValue }
    }
    var tailPhase: Double {
        get { state.tailPhase }
        set { state.tailPhase = newValue }
    }
    var blinkPhase: Double {
        get { state.blinkPhase }
        set { state.blinkPhase = newValue }
    }
    var headTurn: Double {
        get { state.headTurn }
        set { state.headTurn = newValue }
    }

    // MARK: Mouse callbacks
    var onClick: (() -> Void)?
    var onDragStart: ((NSPoint) -> Void)?
    var onDragMove: ((NSPoint) -> Void)?
    var onDragEnd: ((NSPoint) -> Void)?

    private var mouseDownGlobal: NSPoint?
    private var didDrag = false
    private static let dragThreshold: CGFloat = 4

    /// Padding around the cat's footprint for the host window. Allows
    /// jump arcs and bobbing motion to not get clipped.
    static let padding: CGFloat = 30

    // MARK: Init

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.isOpaque = false
        layer?.backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError() }

    func setPose(_ pose: CatPose, facing: CatFacing) {
        state.pose = pose
        state.facing = facing
        needsDisplay = true
    }

    /// Returns the cat's footprint size for the current pose, plus a
    /// little extra room — used to set the host window's size.
    var spriteSize: NSSize {
        let fp = CartoonCat.footprint(for: state.pose)
        return NSSize(width: fp.width, height: fp.height)
    }

    func desiredWindowSize() -> NSSize {
        let s = spriteSize
        return NSSize(width: s.width + Self.padding * 2,
                      height: s.height + Self.padding * 2 + 50) // extra above for jump arc
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let fp = CartoonCat.footprint(for: state.pose)
        // Cat anchor: horizontally centered in the view, feet at
        // bounds.minY + padding so it stands "on the dock".
        let drawRect = CGRect(x: (bounds.width - fp.width) * 0.5,
                              y: Self.padding,
                              width: fp.width,
                              height: fp.height)
        CartoonCat.draw(in: ctx, bounds: drawRect, groundPad: 0, state: state)
    }

    // MARK: Hit testing — only the cat's body footprint catches clicks

    override func hitTest(_ point: NSPoint) -> NSView? {
        let local = self.convert(point, from: superview)
        let fp = CartoonCat.footprint(for: state.pose)
        let drawRect = CGRect(x: (bounds.width - fp.width) * 0.5,
                              y: Self.padding + state.hopOffset,
                              width: fp.width,
                              height: fp.height)
        // Slightly inset so transparent pixels around the cat don't
        // also catch clicks intended for windows behind us.
        let interactive = drawRect.insetBy(dx: 4, dy: 4)
        return interactive.contains(local) ? self : nil
    }

    // MARK: Mouse events

    override func mouseDown(with event: NSEvent) {
        mouseDownGlobal = NSEvent.mouseLocation
        didDrag = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = mouseDownGlobal else { return }
        let now = NSEvent.mouseLocation
        if !didDrag {
            let dx = now.x - start.x, dy = now.y - start.y
            if dx*dx + dy*dy >= Self.dragThreshold * Self.dragThreshold {
                didDrag = true
                onDragStart?(now)
            }
        }
        if didDrag { onDragMove?(now) }
    }

    override func mouseUp(with event: NSEvent) {
        let now = NSEvent.mouseLocation
        if didDrag {
            onDragEnd?(now)
        } else {
            onClick?()
        }
        mouseDownGlobal = nil
        didDrag = false
    }
}
