import AppKit

enum PetViewTests {

    static var all: [MiniTest] {
        return [
            ("PetView/setPose updates state", test_setPose_updatesState),
            ("PetView/desiredWindowSize larger than sprite", test_desiredWindowSize_larger),
            ("PetView/hitTest returns nil for transparent corner", test_hitTest_transparentCorner),
            ("PetView/setPose accepts every pose without throwing", test_setPose_allPoses),
            ("PetView/spriteSize follows footprint per pose", test_spriteSize_followsFootprint),
            ("PetView/desiredWindowSize includes padding both sides", test_desiredWindowSize_includesPadding),
            ("PetView/desiredWindowSize includes jump headroom", test_desiredWindowSize_jumpHeadroom),
            ("PetView/initial state matches CatState defaults", test_initialState_defaults),
            ("PetView/walk and breath phase setters round-trip", test_phases_roundTrip),
            ("PetView/hopOffset round-trips", test_hopOffset_roundTrip),
        ]
    }

    private static let allPoses: [CatPose] = [
        .walking, .sitting, .sleeping, .alert, .pawingUp,
        .yawning, .stretching, .jumpCrouch, .jumping,
        .jumpLand, .held, .meowing,
    ]

    static func test_setPose_updatesState() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        v.setPose(.sleeping, facing: .left)
        try miniAssertEqual(v.pose, .sleeping)
        try miniAssertEqual(v.facing, .left)
    }

    static func test_desiredWindowSize_larger() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 200, height: 200))
        v.setPose(.sitting, facing: .right)
        let s = v.spriteSize
        let w = v.desiredWindowSize()
        try miniAssertGreater(w.width, s.width)
        try miniAssertGreater(w.height, s.height)
    }

    static func test_hitTest_transparentCorner() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 400, height: 400))
        v.setPose(.sitting, facing: .right)
        try miniAssertNil(v.hitTest(NSPoint(x: 5, y: 5)))
    }

    static func test_setPose_allPoses() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        for pose in allPoses {
            v.setPose(pose, facing: .right)
            try miniAssertEqual(v.pose, pose)
        }
    }

    static func test_spriteSize_followsFootprint() throws {
        // PetView.spriteSize must mirror CartoonCat.footprint so the
        // controller's window-placement math stays consistent.
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        for pose in allPoses {
            v.setPose(pose, facing: .right)
            let fp = CartoonCat.footprint(for: pose)
            try miniAssertEqual(v.spriteSize.width, fp.width, accuracy: 0.001)
            try miniAssertEqual(v.spriteSize.height, fp.height, accuracy: 0.001)
        }
    }

    static func test_desiredWindowSize_includesPadding() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        v.setPose(.walking, facing: .right)
        let pad = PetView.padding
        let w = v.desiredWindowSize()
        // Width should be sprite + 2 * padding.
        try miniAssertEqual(w.width, v.spriteSize.width + pad * 2, accuracy: 0.001)
    }

    static func test_desiredWindowSize_jumpHeadroom() throws {
        // Extra vertical room for the jump arc — the window must be
        // strictly taller than the sprite + 2*pad.
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 300, height: 300))
        v.setPose(.walking, facing: .right)
        let pad = PetView.padding
        let w = v.desiredWindowSize()
        try miniAssertGreater(w.height, v.spriteSize.height + pad * 2)
    }

    static func test_initialState_defaults() throws {
        let v = PetView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        try miniAssertEqual(v.pose, .sitting)
        try miniAssertEqual(v.facing, .right)
        try miniAssertEqual(v.hopOffset, 0, accuracy: 0.001)
    }

    static func test_phases_roundTrip() throws {
        let v = PetView(frame: .zero)
        v.walkPhase = 0.42
        v.breathPhase = 0.91
        v.tailPhase = 0.13
        v.blinkPhase = 0.0
        try miniAssertEqual(v.walkPhase, 0.42, accuracy: 0.0001)
        try miniAssertEqual(v.breathPhase, 0.91, accuracy: 0.0001)
        try miniAssertEqual(v.tailPhase, 0.13, accuracy: 0.0001)
        try miniAssertEqual(v.blinkPhase, 0.0, accuracy: 0.0001)
    }

    static func test_hopOffset_roundTrip() throws {
        let v = PetView(frame: .zero)
        v.hopOffset = 64
        try miniAssertEqual(v.hopOffset, 64, accuracy: 0.001)
    }
}
