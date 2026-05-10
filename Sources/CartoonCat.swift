import AppKit
import Foundation

// MARK: - Public state

/// Visual poses Mega can be drawn in. Each maps to one of the
/// hand-drawn cartoon PNGs the user supplied (or to a small set of
/// frames cycled by phase).
enum CatPose {
    case walking      // 4-frame gait cycle
    case sitting      // sit + sit_blink alternation
    case sleeping     // sleep + sleep_2 slow alternation (breathing)
    case alert        // sit_alert — ears perked, noticed something
    case pawingUp     // sit_paw_up — playful paw raise
    case yawning      // yawn — wide-mouth yawn (post-sleep)
    case stretching   // stretch — long forward stretch (post-sleep)
    case jumpCrouch   // jump_crouch — loaded, about to launch
    case jumping      // jump_air — body fully stretched mid-leap
    case jumpLand     // jump_land — front paws splayed on touchdown
    case held         // held — being dragged, looking up surprised
    case meowing      // meow — head up, mouth wide
}

enum CatFacing { case left, right }

/// Per-frame parameters used by the renderer.
struct CatState {
    var pose: CatPose = .sitting
    var facing: CatFacing = .right
    var walkPhase: Double = 0     // 0..1, drives walk-cycle frame selection
    var breathPhase: Double = 0   // 0..1, slow breathing alternation for sleep
    var tailPhase: Double = 0     // unused (kept for API compatibility)
    var blinkPhase: Double = 1    // 0..1, V-curve. <0.5 = blink in progress
    var headTurn: Double = 0      // unused
    var earTwitch: Double = 0     // unused
    var hopOffset: CGFloat = 0    // vertical lift during jumps
}

// MARK: - Drawing (image-based)

enum CartoonCat {

    // MARK: - Sprite cache

    private static let sprites: [String: NSImage] = loadAllSprites()

    private static func loadAllSprites() -> [String: NSImage] {
        let names = [
            "walk_1", "walk_2", "walk_3", "walk_4",
            "sit", "sit_blink", "sit_alert", "sit_paw_up",
            "sleep", "sleep_2", "stretch", "yawn",
            "jump_crouch", "jump_air", "jump_land",
            "held", "meow",
        ]
        var out: [String: NSImage] = [:]
        for name in names {
            if let img = loadSprite(named: name) {
                out[name] = img
            }
        }
        return out
    }

    private static func loadSprite(named name: String) -> NSImage? {
        let bundle = Bundle.main
        if let url = bundle.url(forResource: name, withExtension: "png", subdirectory: "Sprites")
            ?? bundle.url(forResource: name, withExtension: "png"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        // Dev-build fallback: load relative to the executable so unit
        // tests and ad-hoc test binaries can find sprites without an
        // .app bundle.
        if let exec = bundle.executableURL?.deletingLastPathComponent().deletingLastPathComponent() {
            let candidate = exec.appendingPathComponent("Resources/Sprites/\(name).png")
            if let img = NSImage(contentsOf: candidate) { return img }
        }
        return nil
    }

    // MARK: - Layout

    /// Footprint relative to feet anchor (0,0 = bottom-center). Sized
    /// per pose so Mega stays at consistent visual scale across his
    /// (very different) body shapes.
    static func footprint(for pose: CatPose) -> CGRect {
        let (w, h): (CGFloat, CGFloat)
        switch pose {
        case .walking:      (w, h) = (140, 86)
        case .sitting:      (w, h) = (90, 124)
        case .alert:        (w, h) = (95, 125)
        case .pawingUp:     (w, h) = (98, 124)
        case .sleeping:     (w, h) = (130, 82)
        case .stretching:   (w, h) = (165, 76)
        case .yawning:      (w, h) = (78, 110)
        case .jumpCrouch:   (w, h) = (148, 76)
        case .jumping:      (w, h) = (172, 76)
        case .jumpLand:     (w, h) = (105, 100)
        case .held:         (w, h) = (94, 92)
        case .meowing:      (w, h) = (78, 116)
        }
        return CGRect(x: -w/2, y: 0, width: w, height: h)
    }

    /// Resolves the actual sprite to draw, honoring frame cycling and
    /// breathing alternation for the few poses that need them.
    private static func sprite(for state: CatState) -> NSImage? {
        switch state.pose {

        case .walking:
            // 4-frame walk cycle.
            let normalized = state.walkPhase - floor(state.walkPhase)
            let frame = min(3, Int(normalized * 4))
            return sprites["walk_\(frame + 1)"]

        case .sitting:
            // Blink: blinkPhase is a V-curve set by the controller. It
            // dips below 1 only briefly during a blink event.
            return state.blinkPhase < 0.5 ? sprites["sit_blink"] : sprites["sit"]

        case .alert:        return sprites["sit_alert"]
        case .pawingUp:     return sprites["sit_paw_up"]

        case .sleeping:
            // Slow alternation (1 swap per breath cycle).
            let phase = state.breathPhase - floor(state.breathPhase)
            return phase < 0.5 ? sprites["sleep"] : sprites["sleep_2"]

        case .yawning:      return sprites["yawn"]
        case .stretching:   return sprites["stretch"]
        case .jumpCrouch:   return sprites["jump_crouch"]
        case .jumping:      return sprites["jump_air"]
        case .jumpLand:     return sprites["jump_land"]
        case .held:         return sprites["held"]
        case .meowing:      return sprites["meow"]
        }
    }

    // MARK: - Render

    static func draw(in ctx: CGContext,
                     bounds: CGRect,
                     groundPad: CGFloat,
                     state: CatState) {
        let baseFootprint = footprint(for: state.pose)

        // Subtle breathing scale on still poses.
        let breathScale: CGFloat = {
            switch state.pose {
            case .sitting, .alert, .pawingUp:
                return 1 + 0.020 * CGFloat(sin(state.breathPhase * 2 * .pi))
            case .sleeping:
                return 1 + 0.030 * CGFloat(sin(state.breathPhase * 2 * .pi))
            default:
                return 1.0
            }
        }()

        // Walk gait bob.
        let walkBob: CGFloat = {
            guard state.pose == .walking else { return 0 }
            return CGFloat(abs(sin(state.walkPhase * .pi * 2))) * 2.5
        }()

        let drawW = baseFootprint.width * breathScale
        let drawH = baseFootprint.height * breathScale
        let drawX = bounds.midX - drawW / 2
        let drawY = bounds.minY + groundPad + state.hopOffset + walkBob

        // Ground shadow — softer when airborne.
        ctx.saveGState()
        let shadowAlpha = max(0.06, min(0.22, 0.22 - state.hopOffset * 0.0018))
        let shadowMul: CGFloat
        switch state.pose {
        case .sleeping, .stretching: shadowMul = 0.65
        case .jumping:               shadowMul = 0.40
        case .jumpCrouch:            shadowMul = 0.60
        default:                     shadowMul = 0.55
        }
        let shadowW = drawW * shadowMul
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: shadowAlpha))
        ctx.fillEllipse(in: CGRect(x: bounds.midX - shadowW / 2,
                                   y: bounds.minY + groundPad - 4,
                                   width: shadowW,
                                   height: 6))
        ctx.restoreGState()

        guard let img = sprite(for: state),
              let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return
        }

        ctx.saveGState()
        ctx.interpolationQuality = .high

        if state.facing == .left {
            // Flip horizontally around the cat's center.
            ctx.translateBy(x: drawX + drawW, y: drawY)
            ctx.scaleBy(x: -1, y: 1)
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: drawW, height: drawH))
        } else {
            ctx.draw(cg, in: CGRect(x: drawX, y: drawY, width: drawW, height: drawH))
        }

        ctx.restoreGState()
    }
}
