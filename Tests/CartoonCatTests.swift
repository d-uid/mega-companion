import AppKit

/// Tests for the CartoonCat sprite/footprint module. Sprite assets are
/// loaded relative to the test binary's parent directory, so the tests
/// are wired into `build.sh test`.
enum CartoonCatTests {

    static var all: [MiniTest] {
        return [
            ("CartoonCat/footprint each pose has positive size", test_footprint_allPoses_positive),
            ("CartoonCat/footprint anchored at bottom-center", test_footprint_anchorIsBottomCenter),
            ("CartoonCat/footprint horizontal poses are wider than tall", test_footprint_horizontalPosesAreWide),
            ("CartoonCat/footprint sleeping is wide and low", test_footprint_sleepingShape),
            ("CartoonCat/footprint sitting is tall and narrow", test_footprint_sittingShape),
            ("CartoonCat/footprint jumping is widest pose", test_footprint_jumpingIsWidest),
            ("CartoonCat/footprint yawning is narrow tall", test_footprint_yawningShape),
            ("CartoonCat/footprint heights stay in safe band", test_footprint_heightBand),
            ("CartoonCat/CatState defaults are reasonable", test_catState_defaults),
            ("CartoonCat/CatState mutates expected fields", test_catState_mutation),
            ("CartoonCat/draw does not crash on every pose", test_draw_smokeAcrossAllPoses),
        ]
    }

    private static let allPoses: [CatPose] = [
        .walking, .sitting, .sleeping, .alert, .pawingUp,
        .yawning, .stretching, .jumpCrouch, .jumping,
        .jumpLand, .held, .meowing,
    ]

    static func test_footprint_allPoses_positive() throws {
        for pose in allPoses {
            let fp = CartoonCat.footprint(for: pose)
            try miniAssertGreater(fp.width, 0)
            try miniAssertGreater(fp.height, 0)
        }
    }

    static func test_footprint_anchorIsBottomCenter() throws {
        // We rely on every pose being horizontally centered at x=0
        // (anchor=feet) and starting at y=0 (bottom = ground). If this
        // ever drifts, the controller's window placement math breaks.
        for pose in allPoses {
            let fp = CartoonCat.footprint(for: pose)
            try miniAssertEqual(fp.minX, -fp.width / 2, accuracy: 0.001,
                                "pose \(pose) not horizontally centered")
            try miniAssertEqual(fp.minY, 0, accuracy: 0.001,
                                "pose \(pose) baseline not at y=0")
        }
    }

    static func test_footprint_horizontalPosesAreWide() throws {
        // The horizontal-body poses (walking, jumping, sleeping,
        // stretching, jumpCrouch) should each be wider than tall.
        let horizontalPoses: [CatPose] = [.walking, .jumping, .sleeping, .stretching, .jumpCrouch]
        for pose in horizontalPoses {
            let fp = CartoonCat.footprint(for: pose)
            try miniAssertGreater(fp.width, fp.height,
                                  "pose \(pose) should be wider than tall")
        }
    }

    static func test_footprint_sleepingShape() throws {
        let fp = CartoonCat.footprint(for: .sleeping)
        try miniAssertGreater(fp.width, fp.height)  // flatter than tall
        try miniAssertGreater(fp.width, 100)
    }

    static func test_footprint_sittingShape() throws {
        let fp = CartoonCat.footprint(for: .sitting)
        try miniAssertGreater(fp.height, fp.width)  // taller than wide
    }

    static func test_footprint_jumpingIsWidest() throws {
        // The mid-leap pose has the cat fully extended horizontally,
        // so it should be at least as wide as every other pose.
        let jumping = CartoonCat.footprint(for: .jumping)
        for pose in allPoses where pose != .jumping {
            try miniAssert(jumping.width >= CartoonCat.footprint(for: pose).width,
                           "jumping should be the widest pose; \(pose) is wider")
        }
    }

    static func test_footprint_yawningShape() throws {
        let fp = CartoonCat.footprint(for: .yawning)
        try miniAssertGreater(fp.height, fp.width)
    }

    static func test_footprint_heightBand() throws {
        // No pose should be smaller than ~50px tall or larger than ~140
        // px tall — that's the visible-on-dock band we tuned for.
        for pose in allPoses {
            let fp = CartoonCat.footprint(for: pose)
            try miniAssert(fp.height >= 50,
                           "pose \(pose) height \(fp.height) below safe band")
            try miniAssert(fp.height <= 140,
                           "pose \(pose) height \(fp.height) above safe band")
        }
    }

    static func test_catState_defaults() throws {
        let s = CatState()
        try miniAssertEqual(s.pose, .sitting)
        try miniAssertEqual(s.facing, .right)
        try miniAssertEqual(s.walkPhase, 0, accuracy: 0.0001)
        try miniAssertEqual(s.breathPhase, 0, accuracy: 0.0001)
        try miniAssertEqual(s.blinkPhase, 1, accuracy: 0.0001)
        try miniAssertEqual(s.hopOffset, 0, accuracy: 0.0001)
    }

    static func test_catState_mutation() throws {
        var s = CatState()
        s.pose = .jumping
        s.facing = .left
        s.walkPhase = 0.4
        s.hopOffset = 32
        try miniAssertEqual(s.pose, .jumping)
        try miniAssertEqual(s.facing, .left)
        try miniAssertEqual(s.walkPhase, 0.4, accuracy: 0.0001)
        try miniAssertEqual(s.hopOffset, 32, accuracy: 0.0001)
    }

    static func test_draw_smokeAcrossAllPoses() throws {
        // Render every pose into a small CGContext to make sure the
        // draw path doesn't crash for any of them. We don't validate
        // pixels — that's what the visual eyeball pass is for.
        let cs = CGColorSpaceCreateDeviceRGB()
        let size = 200
        guard let ctx = CGContext(data: nil, width: size, height: size,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw TestFailure(message: "could not allocate context",
                              file: #file, line: #line)
        }
        for pose in allPoses {
            var state = CatState()
            state.pose = pose
            state.facing = .right
            CartoonCat.draw(in: ctx,
                            bounds: CGRect(x: 10, y: 10, width: 180, height: 180),
                            groundPad: 0,
                            state: state)
        }
    }
}
