import Foundation
import CoreGraphics

enum GeometryTests {

    static var all: [MiniTest] {
        return [
            ("Geometry/quartzToCocoa inverts y", test_quartzToCocoa_invertsY),
            ("Geometry/quartzToCocoa zero origin lands at top", test_quartzToCocoa_zeroOriginRect),
            ("Geometry/quartzToCocoa empty rect", test_quartzToCocoa_emptyRect),

            ("Geometry/selectDock picks largest plausible bar", test_selectDock_picksLargest),
            ("Geometry/selectDock returns nil with no candidates", test_selectDock_emptyReturnsNil),
            ("Geometry/selectDock falls back when none plausible", test_selectDock_fallback),

            ("Geometry/jumpableWindows excludes own pid", test_jumpable_excludesOwnPid),
            ("Geometry/jumpableWindows excludes system UI", test_jumpable_excludesSystemUI),
            ("Geometry/jumpableWindows excludes tiny windows", test_jumpable_excludesTiny),
            ("Geometry/jumpableWindows excludes non-zero layer", test_jumpable_excludesNonZeroLayer),

            ("Geometry/windowUnder returns frontmost", test_windowUnder_frontmost),
            ("Geometry/windowUnder returns nil when no hit", test_windowUnder_noHit),
            ("Geometry/windowUnder inset tolerance", test_windowUnder_insetTolerance),

            ("Geometry/jumpPosition endpoints on baseline", test_jumpPosition_endpoints),
            ("Geometry/jumpPosition midpoint is at peak", test_jumpPosition_midpoint),
            ("Geometry/jumpPosition clamps t out of range", test_jumpPosition_clampsRange),

            ("Geometry/jumpDuration clamped at min", test_jumpDuration_min),
            ("Geometry/jumpDuration clamped at max", test_jumpDuration_max),
            ("Geometry/jumpDuration scales with speed", test_jumpDuration_scalesWithSpeed),

            ("Geometry/clampWalkX keeps inside frame", test_clampWalkX),

            ("Geometry/dockArea bottom dock", test_dockArea_bottom),
            ("Geometry/dockArea left dock", test_dockArea_left),
            ("Geometry/dockArea right dock", test_dockArea_right),
            ("Geometry/dockArea hidden returns nil", test_dockArea_hidden),
            ("Geometry/dockArea threshold rejects tiny gap", test_dockArea_thresholdRejectsTinyGap),

            ("Geometry/jumpPhase alert at start", test_jumpPhase_alertAtStart),
            ("Geometry/jumpPhase crouch after alert", test_jumpPhase_crouchAfterAlert),
            ("Geometry/jumpPhase arc midpoint", test_jumpPhase_arcMidpoint),
            ("Geometry/jumpPhase land after arc", test_jumpPhase_landAfterArc),
            ("Geometry/jumpPhase done after total", test_jumpPhase_doneAfterTotal),
            ("Geometry/jumpPhase boundary at exact alert end", test_jumpPhase_alertExactBoundary),
            ("Geometry/jumpPhase arcT clamped 0..1", test_jumpPhase_arcTClamped),
            ("Geometry/jumpPhase zero-duration arc skips to land", test_jumpPhase_zeroArcDuration),

            ("Geometry/classifyDragDrop hits dock", test_dragDrop_dock),
            ("Geometry/classifyDragDrop hits window", test_dragDrop_window),
            ("Geometry/classifyDragDrop free drift when no hit", test_dragDrop_freeDrift),
            ("Geometry/classifyDragDrop dock takes priority", test_dragDrop_dockBeforeWindow),
            ("Geometry/classifyDragDrop clamps landing to dock pad", test_dragDrop_clampsLanding),
            ("Geometry/classifyDragDrop near-miss within tolerance", test_dragDrop_nearMissWithinTolerance),
            ("Geometry/classifyDragDrop empty window list", test_dragDrop_emptyWindows),
        ]
    }

    // MARK: - jumpPhase

    static func test_jumpPhase_alertAtStart() throws {
        let info = Geometry.jumpPhase(elapsed: 0.05,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssertEqual(info.phase, Geometry.JumpPhase.alert)
        try miniAssertEqual(info.arcT, 0, accuracy: 0.0001)
    }

    static func test_jumpPhase_crouchAfterAlert() throws {
        let info = Geometry.jumpPhase(elapsed: 0.22,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssertEqual(info.phase, Geometry.JumpPhase.crouch)
    }

    static func test_jumpPhase_arcMidpoint() throws {
        // alert=0.18 + crouch=0.10 = 0.28. Arc starts at 0.28, lasts 0.8.
        // Midpoint elapsed = 0.28 + 0.4 = 0.68 -> arcT = 0.5
        let info = Geometry.jumpPhase(elapsed: 0.68,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssertEqual(info.phase, Geometry.JumpPhase.arc)
        try miniAssertEqual(info.arcT, 0.5, accuracy: 0.001)
    }

    static func test_jumpPhase_landAfterArc() throws {
        // pre+arc = 0.28 + 0.8 = 1.08. Land starts at 1.08.
        let info = Geometry.jumpPhase(elapsed: 1.15,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssertEqual(info.phase, Geometry.JumpPhase.land)
    }

    static func test_jumpPhase_doneAfterTotal() throws {
        // Total = 0.28 + 0.8 + 0.18 = 1.26. After that, .done.
        let info = Geometry.jumpPhase(elapsed: 2.0,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssertEqual(info.phase, Geometry.JumpPhase.done)
    }

    static func test_jumpPhase_alertExactBoundary() throws {
        // At elapsed == alertDuration, we should have moved past .alert.
        let info = Geometry.jumpPhase(elapsed: 0.18,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssert(info.phase != Geometry.JumpPhase.alert,
                       "elapsed at alertDuration should leave .alert")
    }

    static func test_jumpPhase_arcTClamped() throws {
        // Pathological: simulate negative elapsed during arc — arcT
        // must still be 0..1.
        let info = Geometry.jumpPhase(elapsed: 1.07,  // just before arc end
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0.8,
                                      landDuration: 0.18)
        try miniAssert(info.arcT >= 0 && info.arcT <= 1,
                       "arcT (\(info.arcT)) outside [0,1]")
    }

    static func test_jumpPhase_zeroArcDuration() throws {
        // Edge case: arcDuration == 0 (instant teleport). Should skip
        // straight to .land without dividing by zero.
        let info = Geometry.jumpPhase(elapsed: 0.30,
                                      alertDuration: 0.18,
                                      crouchDuration: 0.10,
                                      arcDuration: 0,
                                      landDuration: 0.18)
        // Pre = 0.28, arcEnd = 0.28. At elapsed=0.30 we are past arc, in land.
        try miniAssertEqual(info.phase, Geometry.JumpPhase.land)
    }

    // MARK: - classifyDragDrop

    static func test_dragDrop_dock() throws {
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let drop = CGPoint(x: 700, y: 40)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [])
        switch result {
        case .dock(let landing):
            try miniAssertEqual(landing, CGPoint(x: 700, y: 85))
        default:
            throw TestFailure(message: "expected .dock, got \(result)", file: #file, line: #line)
        }
    }

    static func test_dragDrop_window() throws {
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let win = TrackedWindow(windowID: 42, ownerName: "Safari",
                                ownerPID: 200, layer: 0,
                                frame: CGRect(x: 200, y: 300, width: 800, height: 600))
        // Drop point inside the window, well above the dock.
        let drop = CGPoint(x: 600, y: 700)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [win])
        switch result {
        case .window(let id, let landing):
            try miniAssertEqual(id, win.windowID)
            // Landing y should equal the window's top (frame.maxY).
            try miniAssertEqual(landing.y, 900, accuracy: 0.001)
        default:
            throw TestFailure(message: "expected .window, got \(result)", file: #file, line: #line)
        }
    }

    static func test_dragDrop_freeDrift() throws {
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        // Far from dock, no windows.
        let drop = CGPoint(x: 700, y: 500)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [])
        try miniAssertEqual(result, Geometry.DragDropTarget.freeDrift)
    }

    static func test_dragDrop_dockBeforeWindow() throws {
        // A window covers the dock. The dock should still win because
        // we test it first.
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let win = TrackedWindow(windowID: 42, ownerName: "App",
                                ownerPID: 200, layer: 0,
                                frame: CGRect(x: 0, y: 0, width: 1500, height: 200))
        let drop = CGPoint(x: 700, y: 50)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [win])
        switch result {
        case .dock: break  // pass
        default:
            throw TestFailure(message: "expected .dock to win over overlapping window", file: #file, line: #line)
        }
    }

    static func test_dragDrop_clampsLanding() throws {
        // Drop at the very edge of the dock — landing should be padded
        // inward by `dockEdgePad` so the sprite doesn't clip the screen.
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let drop = CGPoint(x: 5, y: 40)  // 5px from left edge
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [],
                                               dockEdgePad: 30)
        switch result {
        case .dock(let landing):
            try miniAssertEqual(landing.x, 30, accuracy: 0.001)
        default:
            throw TestFailure(message: "expected .dock", file: #file, line: #line)
        }
    }

    static func test_dragDrop_nearMissWithinTolerance() throws {
        // Drop 5px below the dock — still counts as dock thanks to the
        // 8px inset tolerance.
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let drop = CGPoint(x: 700, y: -5)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [])
        switch result {
        case .dock: break
        default:
            throw TestFailure(message: "5px-below-dock drop should still count as dock", file: #file, line: #line)
        }
    }

    static func test_dragDrop_emptyWindows() throws {
        // No dock hit and no windows — should be free-drift, not crash.
        let dock = CGRect(x: 0, y: 0, width: 1500, height: 85)
        let drop = CGPoint(x: 700, y: 500)
        let result = Geometry.classifyDragDrop(point: drop,
                                               dockRect: dock,
                                               dockTopY: 85,
                                               windows: [])
        try miniAssertEqual(result, Geometry.DragDropTarget.freeDrift)
    }

    static func test_dockArea_bottom() throws {
        // typical macOS layout: 1512x982 screen, 85px dock at bottom, 38px menu at top.
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 85, width: 1512, height: 859)  // 944 - 85
        let dock = Geometry.dockArea(fullFrame: frame, visibleFrame: visible)
        try miniAssertEqual(dock, CGRect(x: 0, y: 0, width: 1512, height: 85))
    }

    static func test_dockArea_left() throws {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 80, y: 0, width: 1432, height: 944)
        let dock = Geometry.dockArea(fullFrame: frame, visibleFrame: visible)
        try miniAssertEqual(dock, CGRect(x: 0, y: 0, width: 80, height: 944))
    }

    static func test_dockArea_right() throws {
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1432, height: 944)
        let dock = Geometry.dockArea(fullFrame: frame, visibleFrame: visible)
        try miniAssertEqual(dock, CGRect(x: 1432, y: 0, width: 80, height: 944))
    }

    static func test_dockArea_hidden() throws {
        // Dock auto-hidden: no significant gap below visibleFrame.
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 0, width: 1512, height: 944)  // only menu bar gap at top
        try miniAssertNil(Geometry.dockArea(fullFrame: frame, visibleFrame: visible))
    }

    static func test_dockArea_thresholdRejectsTinyGap() throws {
        // 5px gap shouldn't be considered a Dock — likely a stylistic margin.
        let frame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visible = CGRect(x: 0, y: 5, width: 1512, height: 939)
        try miniAssertNil(Geometry.dockArea(fullFrame: frame, visibleFrame: visible))
    }

    // MARK: quartzToCocoa

    static func test_quartzToCocoa_invertsY() throws {
        let q = CGRect(x: 10, y: 20, width: 100, height: 50)
        let c = Geometry.quartzToCocoa(q, primaryHeight: 1000)
        try miniAssertEqual(c, CGRect(x: 10, y: 930, width: 100, height: 50))
    }

    static func test_quartzToCocoa_zeroOriginRect() throws {
        let q = CGRect(x: 0, y: 0, width: 100, height: 24)
        let c = Geometry.quartzToCocoa(q, primaryHeight: 900)
        try miniAssertEqual(c.maxY, 900, accuracy: 0.001)
    }

    static func test_quartzToCocoa_emptyRect() throws {
        let c = Geometry.quartzToCocoa(.zero, primaryHeight: 1080)
        try miniAssertEqual(c, CGRect(x: 0, y: 1080, width: 0, height: 0))
    }

    // MARK: selectDock

    static func test_selectDock_picksLargest() throws {
        let indicator = makeWindow(id: 1, owner: "Dock", layer: 20,
                                   frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        let bar = makeWindow(id: 2, owner: "Dock", layer: 20,
                             frame: CGRect(x: 200, y: 1000, width: 1200, height: 90))
        let drop = makeWindow(id: 3, owner: "Dock", layer: 20,
                              frame: CGRect(x: 0, y: 1050, width: 80, height: 60))
        try miniAssertEqual(Geometry.selectDock([indicator, bar, drop])?.windowID, bar.windowID)
    }

    static func test_selectDock_emptyReturnsNil() throws {
        try miniAssertNil(Geometry.selectDock([]))
    }

    static func test_selectDock_fallback() throws {
        let tiny = makeWindow(id: 1, owner: "Dock", layer: 20,
                              frame: CGRect(x: 0, y: 0, width: 8, height: 8))
        try miniAssertEqual(Geometry.selectDock([tiny])?.windowID, tiny.windowID)
    }

    // MARK: jumpableWindows

    static func test_jumpable_excludesOwnPid() throws {
        let myPID: pid_t = 42
        let mine = makeWindow(id: 1, owner: "MegaPet", layer: 0, pid: myPID,
                              frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let other = makeWindow(id: 2, owner: "Safari", layer: 0, pid: 99,
                               frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let res = Geometry.jumpableWindows(from: [mine, other], myPID: myPID)
        try miniAssertEqual(res.map(\.windowID), [other.windowID])
    }

    static func test_jumpable_excludesSystemUI() throws {
        let safari = makeWindow(id: 2, owner: "Safari", layer: 0, pid: 200,
                                frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let dock = makeWindow(id: 3, owner: "Dock", layer: 20, pid: 201,
                              frame: CGRect(x: 0, y: 0, width: 1200, height: 80))
        let server = makeWindow(id: 4, owner: "Window Server", layer: 0, pid: 202,
                                frame: CGRect(x: 0, y: 0, width: 1200, height: 80))
        let cc = makeWindow(id: 5, owner: "Control Center", layer: 0, pid: 203,
                            frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let res = Geometry.jumpableWindows(from: [safari, dock, server, cc], myPID: 100)
        try miniAssertEqual(res.map(\.windowID), [safari.windowID])
    }

    static func test_jumpable_excludesTiny() throws {
        let big = makeWindow(id: 1, owner: "Safari", layer: 0, pid: 200,
                             frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let tooltip = makeWindow(id: 2, owner: "Safari", layer: 0, pid: 200,
                                 frame: CGRect(x: 0, y: 0, width: 50, height: 30))
        let res = Geometry.jumpableWindows(from: [big, tooltip], myPID: 100)
        try miniAssertEqual(res.map(\.windowID), [big.windowID])
    }

    static func test_jumpable_excludesNonZeroLayer() throws {
        let modal = makeWindow(id: 1, owner: "Safari", layer: 8,
                               frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        let res = Geometry.jumpableWindows(from: [modal], myPID: 100)
        try miniAssertTrue(res.isEmpty)
    }

    // MARK: windowUnder

    static func test_windowUnder_frontmost() throws {
        let back = makeWindow(id: 1, owner: "A", layer: 0,
                              frame: CGRect(x: 0, y: 0, width: 500, height: 500))
        let front = makeWindow(id: 2, owner: "B", layer: 0,
                               frame: CGRect(x: 100, y: 100, width: 200, height: 200))
        let res = Geometry.windowUnder(point: CGPoint(x: 150, y: 150), in: [front, back])
        try miniAssertEqual(res?.windowID, front.windowID)
    }

    static func test_windowUnder_noHit() throws {
        let w = makeWindow(id: 1, owner: "A", layer: 0,
                           frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        try miniAssertNil(Geometry.windowUnder(point: CGPoint(x: 500, y: 500), in: [w]))
    }

    static func test_windowUnder_insetTolerance() throws {
        let w = makeWindow(id: 1, owner: "A", layer: 0,
                           frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let res = Geometry.windowUnder(point: CGPoint(x: 105, y: 50), in: [w], inset: -10)
        try miniAssertEqual(res?.windowID, w.windowID)
    }

    // MARK: jumpPosition

    static func test_jumpPosition_endpoints() throws {
        let s = CGPoint(x: 0, y: 100)
        let e = CGPoint(x: 200, y: 200)
        let start = Geometry.jumpPosition(start: s, end: e, peakHeight: 80, t: 0)
        let end   = Geometry.jumpPosition(start: s, end: e, peakHeight: 80, t: 1)
        try miniAssertEqual(start.point, s)
        try miniAssertEqual(start.hopOffset, 0, accuracy: 0.001)
        try miniAssertEqual(end.point, e)
        try miniAssertEqual(end.hopOffset, 0, accuracy: 0.001)
    }

    static func test_jumpPosition_midpoint() throws {
        let mid = Geometry.jumpPosition(start: .zero, end: CGPoint(x: 100, y: 0),
                                        peakHeight: 50, t: 0.5)
        try miniAssertEqual(mid.point.x, 50, accuracy: 0.001)
        try miniAssertEqual(mid.hopOffset, 50, accuracy: 0.001)
    }

    static func test_jumpPosition_clampsRange() throws {
        let before = Geometry.jumpPosition(start: .zero, end: CGPoint(x: 10, y: 0),
                                           peakHeight: 50, t: -1)
        let after = Geometry.jumpPosition(start: .zero, end: CGPoint(x: 10, y: 0),
                                          peakHeight: 50, t: 2)
        try miniAssertEqual(before.point, .zero)
        try miniAssertEqual(after.point, CGPoint(x: 10, y: 0))
    }

    // MARK: jumpDuration

    static func test_jumpDuration_min() throws {
        // Zero distance — should hit the 0.4s floor exactly.
        let d = Geometry.jumpDuration(start: .zero, end: .zero)
        try miniAssertEqual(d, 0.4, accuracy: 0.001)
    }

    static func test_jumpDuration_max() throws {
        let d = Geometry.jumpDuration(start: .zero, end: CGPoint(x: 5000, y: 0))
        try miniAssertEqual(d, 1.2, accuracy: 0.001)
    }

    static func test_jumpDuration_scalesWithSpeed() throws {
        let slow = Geometry.jumpDuration(start: .zero, end: CGPoint(x: 600, y: 0), speedMultiplier: 0.5)
        let fast = Geometry.jumpDuration(start: .zero, end: CGPoint(x: 600, y: 0), speedMultiplier: 2.0)
        try miniAssertGreater(slow, fast)
    }

    // MARK: clampWalkX

    static func test_clampWalkX() throws {
        let frame = CGRect(x: 100, y: 0, width: 400, height: 80)
        try miniAssertEqual(Geometry.clampWalkX(desired: 50, in: frame), 130)
        try miniAssertEqual(Geometry.clampWalkX(desired: 600, in: frame), 470)
        try miniAssertEqual(Geometry.clampWalkX(desired: 250, in: frame), 250)
    }

    // MARK: helper

    static func makeWindow(id: CGWindowID,
                           owner: String,
                           layer: Int,
                           pid: pid_t = 100,
                           frame: CGRect) -> TrackedWindow {
        TrackedWindow(windowID: id,
                      ownerName: owner,
                      ownerPID: pid,
                      layer: layer,
                      frame: frame)
    }
}
