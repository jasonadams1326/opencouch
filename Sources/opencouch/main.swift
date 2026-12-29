import AppKit
import CouchCore
import SwiftUI

final class App: NSObject, NSApplicationDelegate {
    private let pad = Pad(), mic = Mic(), overlay = Overlay()
    private let mapper = Mapper()
    /// Terminal work happens here, in order, so slow calls never stall the controller.
    private let work = DispatchQueue(label: "work", qos: .userInteractive)
    private var place = Place.off
    private var active: Bool { place == .terminal }
    private var inBrowser = false
    /// Remembered while hopping back and forth.
    private var hands = BrowserHands()
    private var browserTimer: Timer?
    private var psPressed = Date.distantPast
    private var scrollRest = (x: 0.0, y: 0.0)
    private var resync = true
    private var menu: Menu? { didSet { mapper.menuOpen = menu != nil; if mapper.menuIsWheel != (menu?.wheel != nil) { mapper.menuIsWheel = menu?.wheel != nil }; overlay.show(menu) } }
    private var agent = Agent.claude
    private var autoSend: Bool {
        get { UserDefaults.standard.bool(forKey: "autoSend") }
        set { UserDefaults.standard.set(newValue, forKey: "autoSend") }
    }
    private var useControllerMic = UserDefaults.standard.object(forKey: "controllerMic") as? Bool ?? true { didSet { UserDefaults.standard.set(useControllerMic, forKey: "controllerMic") } }
    private var talk = 0
    /// Where and when the current recording began. `ready` completes once `focus` is known.
    private final class Origin { let began = Date(); let ready = DispatchGroup(); var focus: Terminal.Focus? }
    private var origin = Origin()
    private var scrollAimed = Date.distantPast, lastScroll = Date.distantPast
    private var status: NSStatusItem!
    private var battery: Int?, charging = false

    func applicationDidFinishLaunching(_: Notification) {
        let trusted = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
        log("started, accessibility=\(trusted) blackhole=\(Mic.available)")
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = NSImage(systemSymbolName: "gamecontroller.fill", accessibilityDescription: "Open Couch")
        status.menu = NSMenu()
        status.menu?.addItem(withTitle: "Settings…", action: #selector(openSettings), keyEquivalent: ",").target = self
        status.menu?.addItem(withTitle: "Quit Open Couch", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        GameMode.restore(); DefaultInput.restore()

        pad.onReport = { [weak self] r in self?.receive(r) }
        pad.onConnection = { [weak self] on in
            guard let self else { return }
            resync = true
            if on { battery = nil; updateLight() } else { perform(mapper.reset()); menu = nil }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.updateActive() }
        updateActive()
        pad.start()
        if ProcessInfo.processInfo.environment["OPENCOUCH_TEST"] == "1" { listenForTests() }
    }

    @MainActor @objc private func openSettings() { Settings.show() }

    func applicationWillTerminate(_: Notification) {
        perform(mapper.reset())
        pad.setMic(false); pad.flush()
        Keys.holdControl(false)
        DefaultInput.restore()
        GameMode.restore(); GameMode.flush()
    }

    private func updateActive() {
        let app = NSWorkspace.shared.frontmostApplication
        // macOS opens its Games app on the same PS press that is meant to bring Ghostty back.
        if app?.bundleIdentifier == "com.apple.games", Date().timeIntervalSince(psPressed) < 3 {
            log("PS opened Games, going back to Ghostty")
            app?.hide()
            return openGhostty()
        }
        let terminal = app?.bundleIdentifier == Terminal.bundleID
        let wasInBrowser = inBrowser
        inBrowser = !terminal && (app.map(Windows.isBrowser) ?? false)
        go(to: terminal ? .terminal : inBrowser && hands.mouse ? .mouse : .off)
        browserTimer?.invalidate(); browserTimer = nil
        guard inBrowser else { return }
        lookForGame(announce: !wasInBrowser)
        // Switching tabs does not tell us anything, so keep looking.
        browserTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.lookForGame(announce: false) }
    }

    private func lookForGame(announce: Bool) {
        guard pad.connected, let app = NSWorkspace.shared.frontmostApplication else { return }
        work.async { [self] in
            let title = Windows.frontTitle(app)
            DispatchQueue.main.async { [self] in
                guard inBrowser, !mapper.talking, menu == nil, NSWorkspace.shared.frontmostApplication == app else { return }
                let changed = hands.see(title: title)
                if changed { log("browser: \(hands.mouse ? "mouse" : "game has the controller")"); go(to: hands.mouse ? .mouse : .off) }
                if changed || announce { sayMouse() }
            }
        }
    }

    private func openGhostty() { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Ghostty.app")) }

    private func go(to new: Place) {
        guard new != place else { return }
        perform(mapper.reset()); menu = nil
        place = new
        if new == .off { pad.setMic(false) }
        pad.setExclusive(new != .off)
        resync = true
        updateLight()
    }

    private func sayMouse() {
        overlay.hud(hands.mouse ? "Mouse on. Touchpad for games" : "Controller goes to the page. Touchpad for mouse", hands.mouse ? .white : .green, seconds: 2.5)
    }

    private func toggleMouse() {
        guard inBrowser else { return }
        hands.toggle()
        go(to: hands.mouse ? .mouse : .off)
        sayMouse()
    }

    private func updateLight() {
        guard place != .off else { return }
        if mapper.talking { pad.setLight(255, 0, 0) }
        else if place == .mouse { pad.setLight(255, 255, 255) }
        else if autoSend { pad.setLight(0, 255, 60) }
        else { pad.setLight(0, 60, 255) }
    }

    private func receive(_ r: PadReport) {
        switch r {
        case .audio(let frame): if mapper.talking { mic.feed(frame) }
        case .state(let s):
            noteBattery(s)
            if resync { resync = false; perform(mapper.reset(held: s.buttons)); return }
            perform(mapper.feed(s, now: ProcessInfo.processInfo.systemUptime, place: place))
        }
    }

    private func noteBattery(_ s: PadState) {
        guard let level = s.battery, level != battery || s.charging != charging else { return }
        let wasLow = (battery ?? 100) <= 15
        battery = level; charging = s.charging
        log("battery \(level)%\(charging ? " charging" : "")")
        status.button?.toolTip = "Controller battery \(level)%"
        if level <= 15, !charging, !wasLow, !mapper.talking { overlay.hud("Controller battery low: \(level)%", .orange, seconds: 5) }
    }

    private func perform(_ actions: [Action]) { actions.forEach(perform) }

    private func perform(_ a: Action) {
        switch a {
        case .talkStart: startTalking()
        case .talkStop: stopTalking()
        case .enter: key(Keys.enter)
        case .escape: key(Keys.escape)
        case .agentMode: key(Keys.tab, .maskShift)
        case .clearPrompt: work.async { for _ in 0..<12 { Keys.press(Keys.u, .maskControl); usleep(8000) } }
        case .arrow(let d):
            let k = [Direction.up: Keys.up, .down: Keys.down, .left: Keys.left, .right: Keys.right][d]!
            key(k, [.maskNumericPad, .maskSecondaryFn])
        case .agent(let n): work.async { Terminal.agent(n) }
        case .zoom: work.async { Terminal.zoom() }
        case .textSize(let n): work.async { Terminal.textSize(n) }
        case .closeMenu: openClose()
        case .resume: resume()
        case .scroll(let v): scroll(v)
        case .toggleAutoSend: setAutoSend(!autoSend)
        case .pointer(let x, let y): Keys.nudge(x, y)
        case .mouseDown: Keys.button(down: true)
        case .mouseUp: Keys.button(down: false)
        case .rightClick: Keys.rightClick()
        case .browserBack: key(Keys.leftBracket, .maskCommand)
        case .browserTab(let n): key(Keys.tab, n > 0 ? .maskControl : [.maskControl, .maskShift])
        case .scrollPage(let x, let y):
            scrollRest.x += x; scrollRest.y += y
            let ix = scrollRest.x.rounded(.towardZero), iy = scrollRest.y.rounded(.towardZero)
            guard ix != 0 || iy != 0 else { return }
            scrollRest.x -= ix; scrollRest.y -= iy
            Keys.scrollPage(Int32(ix), Int32(iy))
        case .toggleMouse: toggleMouse()
        case .browserMenu: openBrowserMenu()
        case .newAgent: openLauncher()
        case .windowList: openWindows()
        case .newHere(let codex, let tab): startHere(codex ? .codex : .claude, newTab: tab)
        case .wheel(let aim): overlay.wheel(aim)
        case .wheelClose: overlay.clearHUD()
        case .mainMenu: openMainMenu()
        case .ghosttyFront: psPressed = Date(); openGhostty()
        case .menuMove(let n) where menu?.step != nil: menu?.step?(-n)
        case .menuMove(let n): if let m = menu, !m.rows.isEmpty { menu!.selected = (m.selected + n + m.rows.count) % m.rows.count }
        case .menuAim(let d): if menu?.wheel != nil { menu!.wheel = d }
        case .menuPick where menu?.cross != nil: menu?.cross?()
        case .menuPick: if let m = menu, m.rows.indices.contains(m.selected) { menu = nil; m.rows[m.selected].pick() }
        case .menuBack: if let back = menu?.back { back() } else { menu = nil }
        case .menuClose: menu = nil
        case .menuTriangle: menu?.triangle?()
        case .menuSquare: menu?.square?()
        }
    }

    private func key(_ k: CGKeyCode, _ f: CGEventFlags = []) { work.async { Keys.press(k, f) } }

    private func scroll(_ v: Double) {
        let now = Date()
        guard now.timeIntervalSince(lastScroll) > 0.016 else { return }
        // Scrolling goes to whatever is under the pointer, so aim at the focused pane first.
        let aim = now.timeIntervalSince(lastScroll) > 0.4
        lastScroll = now
        work.async {
            if aim, let p = Terminal.paneCenter() { Keys.moveMouse(to: p); usleep(20000) }
            Keys.scroll(Int32(-v * abs(v) * 45))
        }
    }

    // MARK: Talking

    private func startTalking() {
        talk += 1
        updateLight()
        overlay.hud(mapper.handsFree ? "Listening. Press Create to stop" : "Listening", .red, seconds: nil)
        if useControllerMic, pad.isBluetooth, Mic.available {
            GameMode.on(); mic.start(); pad.setMic(true)
            DefaultInput.useController()
        }
        let o = Origin()
        origin = o
        o.ready.enter()
        work.async {
            o.focus = Terminal.focus()
            if o.focus == nil { log("auto-send: cannot tell which terminal is focused") }
            o.ready.leave()
        }
        // Give the input switch a moment, so Wispr opens the right microphone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { Keys.holdControl(true) }
    }

    private func stopTalking() {
        let n = talk
        // Let the last buffered audio reach Wispr before ending the recording.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in
            Keys.holdControl(false)
            pad.setMic(false); mic.stop()
            GameMode.release(after: 20)
            DefaultInput.release(after: 0.7)
            updateLight()
            guard autoSend, active else { return overlay.clearHUD() }
            overlay.hud("Sending…", .green, seconds: 20)
            let o = origin
            DispatchQueue.global().async { [self] in
                let got = Wispr.waitForText(since: o.began)
                usleep(500_000)
                let known = o.ready.wait(timeout: .now() + 5) == .success
                let same = known && o.focus.flatMap { was in Terminal.focus().map(was.matches) } == true
                DispatchQueue.main.async { [self] in
                    guard n == talk, !mapper.talking else { return }
                    log("auto-send: text=\(got) sameTerminal=\(same) active=\(active) on=\(autoSend)")
                    if got, same, active, autoSend { overlay.clearHUD(); key(Keys.enter) }
                    else { overlay.hud("Not sent. Press ✕ to send", .orange, seconds: 3) }
                }
            }
        }
    }

    private func setAutoSend(_ on: Bool) {
        autoSend = on
        updateLight()
        overlay.hud(on ? "Auto-send on" : "Auto-send off", on ? .green : .blue)
    }

    // MARK: Menus

    private func openMainMenu() {
        let rows: [Menu.Row] = [
            .init(title: "New") { [self] in openNew() },
            .init(title: "Resume a conversation  (L3)") { [self] in resume() },
            .init(title: "Close pane or tab  (R3)") { [self] in openClose() },
            .init(title: "Text size  (L1 + D-pad)") { [self] in openTextSize() },
            .init(title: (autoSend ? "Turn auto-send off" : "Turn auto-send on") + "  (R1)") { [self] in setAutoSend(!autoSend) },
            .init(title: "Go to another window  (PS)") { [self] in openWindows() },
            .init(title: "Show all buttons") { [self] in
                let close = { [self] in menu = nil }
                menu = Menu(title: "", rows: [], footer: [], cross: close, triangle: close, square: close, back: { [self] in openMainMenu() }, map: true)
            },
            .init(title: useControllerMic ? "Stop using the controller mic" : "Use the controller mic") { [self] in
                useControllerMic.toggle()
                overlay.hud(useControllerMic ? "Controller mic on" : "Controller mic off", .blue)
            },
        ]
        menu = Menu(title: "Open Couch" + (battery.map { "  ·  battery \($0)%" } ?? ""), rows: rows, footer: ["✕ choose", "○ close"])
    }

    private func openTextSize() {
        let size = { [self] (n: Int) in work.async { Terminal.textSize(n) } }
        menu = Menu(title: "Text size", rows: [], footer: ["↑ larger", "↓ smaller", "□ normal", "✕ done"],
                    cross: { [self] in menu = nil }, step: size, square: { size(0) }, back: { [self] in openMainMenu() })
    }

    private func openClose() {
        work.async { [self] in
            let here = Terminal.here()
            DispatchQueue.main.async { [self] in
                guard active, menu == nil, !mapper.talking else { return }
                guard let here else { return overlay.hud("Can't tell which pane this is", .orange, seconds: 3) }
                let agents = here.agents == 1 ? "1 agent" : "\(here.agents) agents"
                var rows: [Menu.Row] = []
                if here.panes > 1 {
                    rows.append(.init(title: "This pane" + (here.agent.map { "  ·  \($0)" } ?? "")) { [self] in
                        close(asking: here.asksForPane ? "Close this pane?" : nil, ends: here.agent) { Terminal.closePane(here) }
                    })
                }
                rows.append(.init(title: "This whole tab" + (here.agents > 0 ? "  ·  \(agents)" : "")) { [self] in
                    close(asking: here.asksForTab ? "Close this whole tab?" : nil, ends: here.agents > 0 ? agents : nil) { Terminal.closeTab(here) }
                })
                menu = Menu(title: "Close", rows: rows, footer: ["✕ choose", "○ cancel"])
            }
        }
    }

    /// `asking` is nil when Ghostty asks by itself. There X and Circle are Return and Escape, which answer its dialog.
    private func close(asking question: String?, ends: String?, _ go: @escaping () -> String?) {
        let run = { [self] in menu = nil; inTerminal(go) }
        guard let question else { return run() }
        menu = Menu(title: question, rows: [], footer: ["✕ yes" + (ends.map { ", end \($0)" } ?? ""), "○ no"], cross: run)
    }

    private func resume() { inTerminal(Terminal.resume) }

    private func inTerminal(_ job: @escaping () -> String?) {
        work.async { [self] in
            guard let error = job() else { return }
            DispatchQueue.main.async { [self] in log(error); overlay.hud(error, .orange, seconds: 4) }
        }
    }

    private func openBrowserMenu() {
        menu = Menu(title: "Browser", rows: [
            .init(title: "Let the page use the controller  (touchpad)") { [self] in toggleMouse() },
            .init(title: "Show all buttons") { [self] in
                let close = { [self] in menu = nil }
                menu = Menu(title: "", rows: [], footer: [], cross: close, triangle: close, square: close, back: { [self] in openBrowserMenu() }, mouseHelp: true)
            },
            .init(title: "Back to Ghostty  (PS)") { [self] in perform(.ghosttyFront) },
        ], footer: ["✕ choose", "○ close"])
    }

    private func openWindows() {
        work.async { [self] in
            let items = Windows.others()
            DispatchQueue.main.async { [self] in
                guard active, menu == nil, !mapper.talking else { return }
                guard !items.isEmpty else { return overlay.hud("No other windows open", .blue) }
                menu = Menu(title: "Go to", rows: items.map { i in .init(title: i.title) { [self] in work.async { Windows.show(i) } } },
                            footer: ["✕ go", "○ cancel", "PS brings you back"])
            }
        }
    }

    /// The same wheel as holding L2, without holding anything. Starts on Claude pane so X alone is enough.
    private func openNew() {
        menu = Menu(title: "New", rows: [], footer: [], cross: { [self] in
            guard let aim = menu?.wheel else { return }
            menu = nil
            perform(Mapper.slice(aim))
        }, back: { [self] in openMainMenu() }, wheel: .down)
    }

    private func openLauncher() {
        work.async { [self] in
            let repos = Launcher.repos()
            DispatchQueue.main.async { [self] in
                guard active, menu == nil, !mapper.talking else { return }
                if repos.isEmpty { return overlay.hud("No repos in \((Launcher.root as NSString).abbreviatingWithTildeInPath)", .orange, seconds: 4) }
                openLauncher(repos)
            }
        }
    }

    private func openLauncher(_ repos: [String], selected: Int = 0) {
        let kind = agent
        let rows = repos.map { r in Menu.Row(title: r) { [self] in start(kind, r) } }
        var m = Menu(title: "New \(kind.name)", rows: rows, footer: ["✕ open in a new tab", "□ use \(kind == .claude ? "Codex" : "Claude")", "○ cancel"])
        m.selected = selected
        m.square = { [self] in agent = kind == .claude ? .codex : .claude; openLauncher(repos, selected: menu?.selected ?? 0) }
        menu = m
    }

    private func startHere(_ kind: Agent, newTab: Bool) {
        overlay.hud("New \(kind.name) \(newTab ? "tab" : "pane")", .blue, seconds: 60)
        work.async { [self] in
            let error = Launcher.openHere(kind, newTab: newTab)
            DispatchQueue.main.async { [self] in
                if let error { log(error); overlay.hud(error, .orange, seconds: 4) } else { overlay.clearHUD() }
            }
        }
    }

    private func start(_ kind: Agent, _ repo: String) {
        overlay.hud("Starting \(kind.name) in \(repo)", .blue, seconds: 30)
        work.async { [self] in
            let error = Launcher.open(kind, dir: "\(Launcher.root)/\(repo)", newTab: true)
            DispatchQueue.main.async { [self] in
                if let error { log(error); overlay.hud(error, .orange, seconds: 4) } else { overlay.clearHUD() }
            }
        }
    }

    // MARK: Test hook, off unless OPENCOUCH_TEST=1

    private func listenForTests() {
        log("test hook on")
        DistributedNotificationCenter.default().addObserver(forName: .init("opencouch.test"), object: nil, queue: .main) { [self] n in
            let names: [String: PadState.Buttons] = ["cross": .cross, "circle": .circle, "triangle": .triangle, "square": .square, "l1": .l1, "r1": .r1, "l2": .l2,
                "options": .options, "touchpad": .touchpad, "ps": .ps, "up": .up, "down": .down, "left": .left, "right": .right, "l3": .l3, "r3": .r3]
            var s = PadState()
            for w in (n.object as? String ?? "").split(separator: " ").map(String.init) {
                switch w {
                case "stick-right": s.lx = 1
                case "stick-left": s.lx = -1
                case "stick-up": s.ly = -1
                case "stick-down": s.ly = 1
                case "scroll-up": s.ry = -1
                default: s.buttons.formUnion(names[w] ?? [])
                }
            }
            let t = ProcessInfo.processInfo.systemUptime
            var neutral = PadState(); neutral.buttons = []
            let got = mapper.feed(neutral, now: t, place: place) + mapper.feed(s, now: t, place: place)
            log("test \(n.object ?? "") -> \(got) active=\(active)")
            perform(got); perform(mapper.feed(neutral, now: t, place: place))
        }
    }
}

setvbuf(stdout, nil, _IONBF, 0)
// launchd sets no locale, and without one tmux prints "_" instead of tabs, which hides every tmux session from us.
setenv("LC_ALL", "en_US.UTF-8", 1)
if CommandLine.arguments.count == 4, CommandLine.arguments[1] == "--render" {
    if CommandLine.arguments[2] == "repos" { print(Launcher.repos().joined(separator: "\n")); exit(0) }
    if CommandLine.arguments[2] == "here" { print(Terminal.here().map { "\($0)" } ?? "nil"); exit(0) }
    if CommandLine.arguments[2] == "row" { print(Terminal.describeRow()); exit(0) }
    if CommandLine.arguments[2] == "windows" {
        let menu = Menu(title: "Go to", rows: Windows.others().map { .init(title: $0.title) {} }, footer: ["✕ go", "○ cancel", "PS brings you back"])
        exit(MainActor.assumeIsolated { MapView.render(MenuView(menu: menu), to: CommandLine.arguments[3]) } ? 0 : 1)
    }
    if CommandLine.arguments[2] == "settings" { _ = NSApplication.shared; exit(MainActor.assumeIsolated { Settings.render(to: CommandLine.arguments[3]) } ? 0 : 1) }
    let view: AnyView = CommandLine.arguments[2] == "wheel" ? AnyView(WheelView(aim: .down)) : CommandLine.arguments[2] == "new" ? AnyView(WheelView(aim: .down, held: false)) : CommandLine.arguments[2] == "mouse" ? AnyView(MouseHelpView()) : AnyView(MapView())
    exit(MainActor.assumeIsolated { MapView.render(view, to: CommandLine.arguments[3]) } ? 0 : 1)
}
// Starts an agent as the app would: --open <claude|codex> <tab|pane> <folder>
if CommandLine.arguments.count >= 5, CommandLine.arguments[1] == "--open", let kind = Agent(rawValue: CommandLine.arguments[2]) {
    print(Launcher.open(kind, dir: CommandLine.arguments[4], newTab: CommandLine.arguments[3] == "tab") ?? "ok"); exit(0)
}
let app = NSApplication.shared
// Only the settings window, without starting the app.
if CommandLine.arguments.dropFirst().first == "--settings" { app.setActivationPolicy(.accessory); app.finishLaunching(); MainActor.assumeIsolated { Settings.show() }; exit(0) }
let delegate = App()
app.delegate = delegate
app.setActivationPolicy(.accessory)
signal(SIGTERM, SIG_IGN)
let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
term.setEventHandler { app.terminate(nil) }
term.resume()
app.run()
