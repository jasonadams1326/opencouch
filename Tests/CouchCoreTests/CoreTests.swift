import XCTest
@testable import CouchCore

final class CoreTests: XCTestCase {
    func pad(_ b: PadState.Buttons = [], lx: Double = 0, ly: Double = 0, ry: Double = 0) -> PadState {
        var p = PadState(); p.buttons = b; p.lx = lx; p.ly = ly; p.ry = ry; return p
    }
    /// Press and release, returning everything that fired.
    func tap(_ m: Mapper, _ p: PadState) -> [Action] { m.feed(p, now: 0) + m.feed(pad(), now: 0.01) }

    func testParsesBluetoothStateAndNeverReadsAudioAsButtons() {
        var r = [UInt8](repeating: 0, count: 78)
        r[0] = 0x31; r[1] = 0x01; for i in 2..<6 { r[i] = 128 }
        r[9] = 0x20 | 0x08; r[10] = 0x08; r[11] = 0x01; r[54] = 0x01
        guard case .state(let s)? = PadReport.parse(r) else { return XCTFail() }
        XCTAssertEqual(s.buttons, [.cross, .r2, .ps]); XCTAssertEqual(s.lx, 0)
        XCTAssertEqual(s.battery, 15); XCTAssertFalse(s.charging)
        r[1] = 0x02; r[3] = 0xD4
        guard case .audio(let a)? = PadReport.parse(r) else { return XCTFail() }
        XCTAssertEqual(a.count, 71); XCTAssertEqual(a[0], 0xD4)
        XCTAssertNil(PadReport.parse([])); XCTAssertNil(PadReport.parse([0x31, 0]))
    }

    func testButtons() {
        let m = Mapper()
        let table: [(PadState.Buttons, Action)] = [
            (.cross, .enter), (.circle, .escape), (.triangle, .newAgent), (.square, .clearPrompt), (.r1, .toggleAutoSend),
            (.l1, .zoom), (.touchpad, .agentMode), (.options, .mainMenu), (.up, .arrow(.up)), (.left, .arrow(.left))]
        for (b, a) in table { XCTAssertEqual(tap(m, pad(b)), [a]) }
        XCTAssertEqual(tap(m, pad(lx: 1)), [.agent(1)]); XCTAssertEqual(tap(m, pad(lx: -1)), [.agent(-1)])
        XCTAssertEqual(tap(m, pad(ly: -1)), [.arrow(.up)])
        XCTAssertEqual(tap(m, pad(.ps)), [.windowList])
        XCTAssertEqual(tap(m, pad(.l3)), [.resume]); XCTAssertEqual(tap(m, pad(.r3)), [.closeMenu])
    }

    func testL1TapZoomsAndHeldChangesTextSize() {
        let m = Mapper()
        XCTAssertEqual(m.feed(pad(.l1), now: 0), []); XCTAssertEqual(m.feed(pad(), now: 0.1), [.zoom])
        _ = m.feed(pad(.l1), now: 1)
        XCTAssertEqual(m.feed(pad([.l1, .up]), now: 1.1), [.textSize(1)])
        XCTAssertEqual(m.feed(pad([.l1, .up]), now: 1.51), [.textSize(1)], "holding repeats")
        XCTAssertEqual(m.feed(pad(.l1), now: 1.6), [])
        XCTAssertEqual(m.feed(pad([.l1, .down]), now: 1.7), [.textSize(-1)])
        _ = m.feed(pad(.l1), now: 1.8)
        XCTAssertEqual(m.feed(pad([.l1, .left]), now: 1.9), [], "no stray arrows")
        XCTAssertEqual(m.feed(pad(), now: 2), [], "must not zoom after changing the size")
    }

    func testHeldL1IsCalledOffByOtherModes() {
        let m = Mapper()
        _ = m.feed(pad(.l1), now: 0); XCTAssertEqual(m.feed(pad([.l1, .options]), now: 1), [.mainMenu])
        XCTAssertEqual(m.feed(pad(), now: 2), [])
        _ = m.feed(pad(.l1), now: 3); XCTAssertEqual(m.feed(pad([.l1, .r2]), now: 4), [.talkStart])
        XCTAssertEqual(m.feed(pad(), now: 5), [.talkStop]); XCTAssertEqual(m.feed(pad(), now: 6), [])
        _ = m.feed(pad(.l1), now: 7); _ = m.reset(held: .l1)
        XCTAssertEqual(m.feed(pad(), now: 8), [])
    }

    func testStickPressesDoNothingInMenusAndBrowsers() {
        for b: PadState.Buttons in [.l3, .r3] {
            let m = Mapper(); m.menuOpen = true
            XCTAssertEqual(tap(m, pad(b)), [])
            XCTAssertEqual(Mapper().feed(pad(b), now: 0, place: .mouse), [])
        }
    }

    func pad(rx: Double, ry: Double, _ b: PadState.Buttons) -> PadState { var p = pad(b, ry: ry); p.rx = rx; return p }

    func testWheelPicksOnRelease() {
        let table: [(PadState, Action)] = [
            (pad(.l2, ly: 1), .newHere(codex: false, tab: false)), (pad(.l2, ly: -1), .newHere(codex: false, tab: true)),
            (pad(.l2, lx: -1), .newHere(codex: true, tab: false)), (pad(rx: 1, ry: 0, .l2), .newHere(codex: true, tab: true))]
        for (aimed, a) in table {
            let m = Mapper()
            XCTAssertEqual(m.feed(pad(.l2), now: 0), [.wheel(nil)])
            XCTAssertEqual(m.feed(aimed, now: 0.1).count, 1); XCTAssertEqual(m.feed(aimed, now: 0.2), [])
            var stillAimed = aimed; stillAimed.buttons = []
            XCTAssertEqual(m.feed(stillAimed, now: 0.3), [.wheelClose, a])
            XCTAssertEqual(m.feed(stillAimed, now: 0.4), [], "a stick still held must not move or scroll")
        }
    }

    func testWheelCancelAndStickLetGoFirst() {
        let m = Mapper()
        _ = m.feed(pad(.l2), now: 0)
        XCTAssertEqual(m.feed(pad(), now: 0.1), [.wheelClose])
        _ = m.feed(pad(.l2), now: 1); _ = m.feed(pad(.l2, ly: 1), now: 1.1); _ = m.feed(pad(.l2), now: 1.2)
        XCTAssertEqual(m.feed(pad(), now: 1.4), [.wheelClose, .newHere(codex: false, tab: false)])
        _ = m.feed(pad(.l2), now: 2); _ = m.feed(pad(.l2, ly: 1), now: 2.1); _ = m.feed(pad(.l2), now: 2.2)
        XCTAssertEqual(m.feed(pad(.l2), now: 2.8), [.wheel(nil)]); XCTAssertEqual(m.feed(pad(), now: 2.9), [.wheelClose])
    }

    func testWheelFaceButtonsStartOnceAndNeverSend() {
        for (b, a) in [(PadState.Buttons.cross, Action.newHere(codex: false, tab: false)), (.circle, .newHere(codex: true, tab: true))] {
            let m = Mapper()
            _ = m.feed(pad(.l2), now: 0)
            XCTAssertEqual(m.feed(pad([.l2, b]), now: 1), [.wheelClose, a])
            XCTAssertEqual(m.feed(pad(b), now: 2), []); XCTAssertEqual(m.feed(pad(), now: 3), [])
        }
        let m = Mapper(); _ = m.feed(pad(.l2), now: 0)
        XCTAssertEqual(m.reset(), [.wheelClose])
    }

    func testTalkIgnoresOtherInputUntilRelease() {
        let m = Mapper()
        XCTAssertEqual(m.feed(pad(.r2), now: 0), [.talkStart])
        XCTAssertEqual(m.feed(pad([.r2, .cross], lx: 1), now: 1), [])
        XCTAssertEqual(m.feed(pad(.cross), now: 2), [.talkStop])
        XCTAssertEqual(m.feed(pad(.cross), now: 3), [], "X held through talking must not send")
    }

    func testCreateTogglesRecording() {
        do {
            for stop in [PadState.Buttons.create, .r2] {
                let m = Mapper()
                XCTAssertEqual(tap(m, pad(.create)), [.talkStart]); XCTAssertTrue(m.handsFree)
                XCTAssertEqual(tap(m, pad(.cross)), []); XCTAssertEqual(tap(m, pad(lx: 1)), [])
                XCTAssertEqual(tap(m, pad(stop)), [.talkStop]); XCTAssertFalse(m.talking)
                XCTAssertEqual(tap(m, pad(.r2)), [.talkStart, .talkStop], "R2 is still hold to talk")
            }
            let m = Mapper()
            _ = tap(m, pad(.create))
            XCTAssertEqual(m.feed(pad(), now: 1, place: .off), [.talkStop])
        }
    }

    func testTalkEndsOnFocusLossAndReset() {
        let m = Mapper()
        _ = m.feed(pad(.r2), now: 0)
        XCTAssertEqual(m.feed(pad(.r2), now: 1, place: .off), [.talkStop])
        _ = m.feed(pad(), now: 2); _ = m.feed(pad(.r2), now: 3)
        XCTAssertEqual(m.reset(held: .r2), [.talkStop])
        XCTAssertEqual(m.feed(pad(.r2), now: 4), [], "still-held R2 must not restart")
    }

    func testInactiveOnlyAllowsPS() {
        let m = Mapper()
        XCTAssertEqual(m.feed(pad([.cross, .triangle]), now: 0, place: .off), [])
        XCTAssertEqual(m.feed(pad([.cross, .ps]), now: 1, place: .off), [.ghosttyFront])
        XCTAssertEqual(m.feed(pad([.cross, .ps]), now: 2, place: .terminal), [])
    }

    func testMouseMovesClicksAndDrags() {
        let m = Mapper()
        func f(_ p: PadState, _ t: Double) -> [Action] { m.feed(p, now: t, place: .mouse) }
        XCTAssertEqual(f(pad(), 0), [])
        guard case .pointer(let x, let y)? = f(pad(lx: 1), 0.01).first else { return XCTFail() }
        XCTAssertEqual(x, 15, accuracy: 0.01); XCTAssertEqual(y, 0)
        guard case .pointer(let slow, _)? = f(pad(lx: 0.3), 0.02).first else { return XCTFail() }
        XCTAssertLessThan(slow, 1)
        XCTAssertEqual(f(pad(lx: 0.1), 0.03), [], "stick drift must not move the pointer")
        XCTAssertEqual(f(pad(.cross), 0.04), [.mouseDown]); XCTAssertEqual(f(pad(.cross), 0.05), [])
        XCTAssertEqual(f(pad(), 0.06), [.mouseUp])
        _ = f(pad(.cross), 0.07)
        XCTAssertEqual(m.reset(), [.mouseUp], "leaving the browser mid-drag lets go")
        _ = f(pad(), 0.08); _ = f(pad(.cross), 0.09)
        XCTAssertEqual(f(pad([.cross, .ps]), 0.1), [.mouseUp, .ghosttyFront])
    }

    func testTouchpadSwitchesBetweenMouseAndGame() {
        let m = Mapper()
        XCTAssertEqual(m.feed(pad(.touchpad), now: 0, place: .mouse), [.toggleMouse])
        _ = m.feed(pad(), now: 1, place: .off)
        XCTAssertEqual(m.feed(pad([.cross, .options]), now: 2, place: .off), [])
        XCTAssertEqual(m.feed(pad([.cross, .options, .touchpad]), now: 3, place: .off), [.toggleMouse])
    }

    func testMenuWheelAimsAndPicksWithCross() {
        let m = Mapper(); m.menuOpen = true; m.menuIsWheel = true
        XCTAssertEqual(m.feed(pad(lx: 1), now: 0), [.menuAim(.right)]); XCTAssertEqual(m.feed(pad(lx: 1), now: 0.1), [])
        XCTAssertEqual(m.feed(pad(ly: -1), now: 0.2), [.menuAim(.up)], "can sweep round without centring")
        XCTAssertEqual(m.feed(pad(), now: 0.3), [], "aim stays when the stick is let go")
        XCTAssertEqual(tap(m, pad(.cross)), [.menuPick]); XCTAssertEqual(tap(m, pad(.circle)), [.menuBack])
    }

    func testMenuCapturesInput() {
        let m = Mapper(); m.menuOpen = true
        XCTAssertEqual(tap(m, pad(.cross)), [.menuPick]); XCTAssertEqual(tap(m, pad(.circle)), [.menuBack])
        XCTAssertEqual(tap(m, pad(.options)), [.menuClose])
        XCTAssertEqual(tap(m, pad(.r2)), []); XCTAssertEqual(tap(m, pad(ly: 1)), [.menuMove(1)])
        XCTAssertEqual(tap(m, pad(ry: -1)), [.menuMove(-1)], "right stick moves menus and does not scroll")
    }

    func testFlickFiresOnceAndDpadRepeats() {
        let m = Mapper()
        XCTAssertEqual(m.feed(pad(lx: 1), now: 0), [.agent(1)])
        XCTAssertEqual(m.feed(pad(lx: 0.5), now: 0.1), []); XCTAssertEqual(m.feed(pad(lx: 1), now: 0.2), [])
        _ = m.feed(pad(), now: 0.3)
        XCTAssertEqual(m.feed(pad(.down), now: 1), [.arrow(.down)])
        XCTAssertEqual(m.feed(pad(.down), now: 1.2), []); XCTAssertEqual(m.feed(pad(.down), now: 1.41), [.arrow(.down)])
    }
}
