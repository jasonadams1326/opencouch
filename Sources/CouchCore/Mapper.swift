public enum Direction: Equatable { case up, down, left, right }

public enum Action: Equatable {
    case talkStart, talkStop
    case enter, escape, clearPrompt, agentMode, zoom, toggleAutoSend
    case arrow(Direction)
    /// Next pane, rolling over into the next tab or window.
    case agent(Int)
    case scroll(Double)
    case newAgent, mainMenu, ghosttyFront, windowList
    /// Ask what to close, or open the agent's list of old conversations.
    case closeMenu, resume
    /// Larger or smaller text.
    case textSize(Int)
    /// Start an agent in the current folder.
    case newHere(codex: Bool, tab: Bool)
    /// Show the L2 wheel with this slice highlighted, or hide it.
    case wheel(Direction?), wheelClose
    /// Browser: pointer movement and scrolling in points.
    case pointer(Double, Double), scrollPage(Double, Double)
    case mouseDown, mouseUp, rightClick, browserBack, browserTab(Int), browserMenu
    /// Switch a browser between mouse and game.
    case toggleMouse
    /// The open menu is a wheel: aim this slice.
    case menuAim(Direction)
    case menuMove(Int), menuPick, menuBack, menuClose, menuTriangle, menuSquare
}

/// What the controller is driving, decided by the app in front.
public enum Place {
    /// Ghostty: every button does its mapped action.
    case terminal
    /// A browser, with the sticks as a mouse.
    case mouse
    /// Anything else, or a game in a browser. The app in front has the controller; only PS and the touchpad are ours.
    case off
}

/// Turns controller snapshots into actions. Pure: the caller supplies the clock.
public final class Mapper {
    public var menuOpen = false
    /// The open menu is a wheel, so sticks aim instead of stepping.
    public var menuIsWheel = false { didSet { menuAim = nil } }
    private var menuAim: Direction?
    public private(set) var talking = false
    /// Recording was started with Create, so it runs until Create or R2 is pressed.
    public private(set) var handsFree = false

    private var previous: PadState.Buttons = []
    private var stickArmed = true
    private var wheelOpen = false
    private var aim: Direction?
    private var aimLostAt: Double?
    /// The right stick must be let go after aiming the wheel or moving a menu before it scrolls.
    private var scrollArmed = true
    private var mouseHeld = false
    /// L1 is down and has not been used for text size, so letting go zooms the pane.
    private var l1Tap = false
    private var lastFeed: Double?
    private var repeating: PadState.Buttons = []
    private var nextRepeat = 0.0

    public init() {}

    /// Forget held buttons, for example after a disconnect. Ends any recording.
    /// Buttons in `held` must be released before they can fire.
    public func reset(held: PadState.Buttons = []) -> [Action] {
        previous = held; stickArmed = false; scrollArmed = false; repeating = []; l1Tap = false
        defer { talking = false; handsFree = false }
        defer { mouseHeld = false; lastFeed = nil }
        return (talking ? [.talkStop] : []) + closeWheel() + (mouseHeld ? [.mouseUp] : [])
    }

    public func feed(_ s: PadState, now: Double, place: Place = .terminal) -> [Action] {
        let pressed = s.buttons.subtracting(previous)
        let elapsed = min(now - (lastFeed ?? now), 0.05)
        defer { previous = s.buttons; lastFeed = now }

        if talking {
            // Any other key would cancel dictation, so everything but the stop button is ignored.
            _ = flick(s)
            let stop = handsFree ? !pressed.isDisjoint(with: [.create, .r2]) : !s.buttons.contains(.r2)
            guard stop || place == .off else { return [] }
            talking = false; handsFree = false
            return [.talkStop]
        }
        if place == .off {
            if pressed.contains(.ps) { return [.ghosttyFront] }
            return pressed.contains(.touchpad) ? [.toggleMouse] : []
        }

        // Anything that returns before the plain buttons below also calls off a held L1.
        let l1WasTap = l1Tap
        l1Tap = false

        let l2 = s.buttons.contains(.l2)
        // In a menu or on the wheel, either stick will do.
        var stick = s
        if menuOpen || (l2 && place == .terminal) {
            if max(abs(s.rx), abs(s.ry)) > max(abs(s.lx), abs(s.ly)) { stick.lx = s.rx; stick.ly = s.ry }
            scrollArmed = false
        } else if abs(s.ry) < 0.2 { scrollArmed = true }
        let flicked = flick(stick)
        let dpad = dpadPress(s, pressed, now)
        if menuOpen {
            let x = abs(stick.lx), y = abs(stick.ly)
            guard menuIsWheel, pressed.isDisjoint(with: [.cross, .circle, .triangle, .square, .options, .ps]) else { return menu(pressed, flicked ?? dpad) }
            let now = max(x, y) > 0.5 ? (x > y ? (stick.lx > 0 ? Direction.right : .left) : (stick.ly > 0 ? .down : .up)) : dpad
            guard let now, now != menuAim else { return [] }
            menuAim = now
            return [.menuAim(now)]
        }
        if place == .mouse { return mouse(s, pressed, dpad, elapsed) }
        if pressed.contains(.options) { return closeWheel() + [.mainMenu] }
        if pressed.contains(.ps) { return closeWheel() + [.windowList] }
        if pressed.contains(.create) || pressed.contains(.r2) {
            talking = true; handsFree = pressed.contains(.create)
            return closeWheel() + [.talkStart]
        }
        if l2 { return wheel(stick, pressed, now) }
        if wheelOpen {
            let pick = aim
            return closeWheel() + (pick.map { [Self.slice($0)] } ?? [])
        }

        var out: [Action] = []
        if pressed.contains(.cross) { out.append(.enter) }
        if pressed.contains(.circle) { out.append(.escape) }
        if pressed.contains(.triangle) { out.append(.newAgent) }
        if scrollArmed, abs(s.ry) > 0.2 { out.append(.scroll(s.ry)) }

        if pressed.contains(.square) { out.append(.clearPrompt) }
        if pressed.contains(.r1) { out.append(.toggleAutoSend) }
        if pressed.contains(.l3) { out.append(.resume) }
        if pressed.contains(.r3) { out.append(.closeMenu) }
        if pressed.contains(.touchpad) { out.append(.agentMode) }
        if s.buttons.contains(.l1) {
            l1Tap = (l1WasTap || pressed.contains(.l1)) && dpad == nil
            if dpad == .up { out.append(.textSize(1)) } else if dpad == .down { out.append(.textSize(-1)) }
        } else {
            if l1WasTap { out.append(.zoom) }
            if let dpad { out.append(.arrow(dpad)) }
        }
        switch flicked {
        case .left: out.append(.agent(-1))
        case .right: out.append(.agent(1))
        case .up: out.append(.arrow(.up))
        case .down: out.append(.arrow(.down))
        case nil: break
        }
        return out
    }

    private func mouse(_ s: PadState, _ pressed: PadState.Buttons, _ dpad: Direction?, _ dt: Double) -> [Action] {
        var out: [Action] = []
        if mouseHeld, !s.buttons.contains(.cross) { mouseHeld = false; out.append(.mouseUp) }
        if pressed.contains(.ps) { return out + release() + [.ghosttyFront] }
        if pressed.contains(.touchpad) { return out + release() + [.toggleMouse] }
        if pressed.contains(.options) { return out + release() + [.browserMenu] }
        if pressed.contains(.create) || pressed.contains(.r2) {
            talking = true; handsFree = pressed.contains(.create)
            return out + release() + [.talkStart]
        }
        // Gentle near the middle for small targets, fast at the edge.
        func speed(_ x: Double, _ y: Double, _ top: Double) -> (Double, Double)? {
            let m = min((x * x + y * y).squareRoot(), 1)
            guard m > 0.12 else { return nil }
            let v = (m - 0.12) / 0.88, k = v * v * top * dt / m
            return (x * k, y * k)
        }
        if let (x, y) = speed(s.lx, s.ly, 1500) { out.append(.pointer(x, y)) }
        if scrollArmed, let (x, y) = speed(s.rx, s.ry, 2200) { out.append(.scrollPage(x, y)) }
        if pressed.contains(.cross) { mouseHeld = true; out.append(.mouseDown) }
        if pressed.contains(.square) { out.append(.rightClick) }
        if pressed.contains(.triangle) { out.append(.enter) }
        if pressed.contains(.circle) { out.append(.browserBack) }
        if pressed.contains(.l1) { out.append(.browserTab(-1)) }
        if pressed.contains(.r1) { out.append(.browserTab(1)) }
        if let dpad { out.append(.arrow(dpad)) }
        return out
    }

    private func release() -> [Action] {
        defer { mouseHeld = false }
        return mouseHeld ? [.mouseUp] : []
    }

    /// Slices sit where the matching face buttons are.
    public static func slice(_ d: Direction) -> Action {
        switch d {
        case .down: return .newHere(codex: false, tab: false)
        case .up: return .newHere(codex: false, tab: true)
        case .left: return .newHere(codex: true, tab: false)
        case .right: return .newHere(codex: true, tab: true)
        }
    }

    private func closeWheel() -> [Action] {
        defer { wheelOpen = false; aim = nil; aimLostAt = nil }
        return wheelOpen ? [.wheelClose] : []
    }

    /// While L2 is held nothing else fires, so a mistimed press can never send or interrupt.
    private func wheel(_ s: PadState, _ pressed: PadState.Buttons, _ now: Double) -> [Action] {
        if pressed.contains(.l2) { wheelOpen = true; aim = nil; aimLostAt = nil; return [.wheel(nil)] }
        guard wheelOpen else { return [] }
        let faces: [(PadState.Buttons, Direction)] = [(.cross, .down), (.triangle, .up), (.square, .left), (.circle, .right)]
        if let hit = faces.first(where: { pressed.contains($0.0) }) { return closeWheel() + [Self.slice(hit.1)] }

        let old = aim, x = abs(s.lx), y = abs(s.ly)
        if max(x, y) > 0.5 {
            aim = x > y ? (s.lx > 0 ? .right : .left) : (s.ly > 0 ? .down : .up)
            aimLostAt = nil
        } else if max(x, y) < 0.3, aim != nil {
            // Thumbs let go of the stick a moment before the trigger, so the pick lingers briefly.
            if let t = aimLostAt { if now - t > 0.5 { aim = nil; aimLostAt = nil } } else { aimLostAt = now }
        }
        return aim == old ? [] : [.wheel(aim)]
    }

    private func menu(_ pressed: PadState.Buttons, _ move: Direction?) -> [Action] {
        if !pressed.isDisjoint(with: [.options, .ps]) { return [.menuClose] }
        if pressed.contains(.circle) { return [.menuBack] }
        if pressed.contains(.cross) { return [.menuPick] }
        if pressed.contains(.triangle) { return [.menuTriangle] }
        if pressed.contains(.square) { return [.menuSquare] }
        switch move {
        case .up: return [.menuMove(-1)]
        case .down: return [.menuMove(1)]
        default: return []
        }
    }

    /// One result per flick. The stick must return near centre before it fires again.
    private func flick(_ s: PadState) -> Direction? {
        let x = abs(s.lx), y = abs(s.ly)
        if max(x, y) < 0.3 { stickArmed = true; return nil }
        guard stickArmed, max(x, y) > 0.65 else { return nil }
        stickArmed = false
        return x > y ? (s.lx > 0 ? .right : .left) : (s.ly > 0 ? .down : .up)
    }

    private func dpadPress(_ s: PadState, _ pressed: PadState.Buttons, _ now: Double) -> Direction? {
        let all: [(PadState.Buttons, Direction)] = [(.up, .up), (.down, .down), (.left, .left), (.right, .right)]
        for (b, d) in all where pressed.contains(b) { repeating = b; nextRepeat = now + 0.4; return d }
        guard !repeating.isEmpty, s.buttons.contains(repeating) else { repeating = []; return nil }
        guard now >= nextRepeat else { return nil }
        nextRepeat = now + 0.09
        return all.first { $0.0 == repeating }?.1
    }
}
