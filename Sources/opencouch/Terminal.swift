import AppKit
import ApplicationServices
import CouchCore

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

/// Ghostty windows and tabs through Accessibility, panes through tmux. Call off the main thread.
enum Terminal {
    static let bundleID = "com.mitchellh.ghostty"
    static let installedTmux = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux"].first { FileManager.default.isExecutableFile(atPath: $0) }

    static func tmux(_ args: String...) -> (ok: Bool, out: String) { installedTmux.map { run($0, args) } ?? (false, "") }

    static func osascript(_ s: String, _ args: [String] = []) -> (ok: Bool, out: String) {
        run("/usr/bin/osascript", ["-e", s] + args, timeout: 60)
    }

    /// Runs JavaScript against the Ghostty process in front. AppleScript cannot choose between several.
    /// `t` is the selected tab of its front window.
    private static func ghostty(_ js: String) -> String {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundleID else { return "" }
        return script("const t=g.windows[0].selectedTab();" + js, app.processIdentifier).out
    }

    /// `g` is the given Ghostty process and `a` the arguments after it.
    private static func script(_ js: String, _ pid: pid_t, _ args: String...) -> (ok: Bool, out: String) {
        run("/usr/bin/osascript", ["-l", "JavaScript", "-e", "function run(a){const g=Application(Number(a.shift()));\(js)}", String(pid)] + args)
    }

    static func focusedTTY() -> String? {
        let tty = ghostty("return t.focusedTerminal().tty()")
        return tty.isEmpty ? nil : tty
    }

    /// The tmux session in the focused terminal, or nil if it is not running tmux.
    static func session() -> String? {
        let clients = tmux("list-clients", "-F", "#{client_tty}\t#{client_flags}\t#{session_id}").out
            .split(separator: "\n").map { $0.split(separator: "\t").map(String.init) }.filter { $0.count == 3 }
        guard !clients.isEmpty else { return nil }
        let focused = clients.filter { $0[1].split(separator: ",").contains("focused") }
        if focused.count == 1 { return focused[0][2] }
        guard let tty = focusedTTY() else { return nil }
        return clients.first { $0[0] == tty }?[2]
    }

    /// Which tmux session each terminal shows.
    private static func sessionsByTTY() -> [String: String] {
        var shown: [String: String] = [:]
        for c in tmux("list-clients", "-F", "#{client_tty}\t#{session_id}").out.split(separator: "\n") {
            let p = c.split(separator: "\t").map(String.init)
            if p.count == 2 { shown[p[0]] = p[1] }
        }
        return shown
    }

    private typealias Pane = (active: Bool, window: String, pane: String)

    /// Every place to stop in the current tab: its Ghostty splits, with a split that runs tmux replaced by its panes.
    private static func stops() -> (all: [(split: Int, pane: Pane?)], at: Int, split: Int) {
        let p = ghostty("const f=t.focusedTerminal().id(),l=t.terminals();return [l.map(x=>x.id()).indexOf(f)].concat(l.map(x=>x.tty())).join('\\t')")
            .split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard let focused = p.first.flatMap({ Int($0) }), focused >= 0 else { return ([], 0, 0) }
        let shown = sessionsByTTY()
        let all = p.dropFirst().enumerated().flatMap { i, tty -> [(split: Int, pane: Pane?)] in
            let inside = shown[tty].map(panes) ?? []
            return inside.isEmpty ? [(i, nil)] : inside.map { (i, $0) }
        }
        return (all, all.firstIndex { $0.split == focused && $0.pane?.active != false } ?? 0, focused)
    }

    /// For `--render row`: the stops the left stick walks through, with the current one marked.
    static func describeRow() -> String {
        let s = stops()
        return s.all.enumerated().map { "\($0 == s.at ? "* " : "  ")split \($1.split) \($1.pane?.pane ?? "ghostty")" }.joined(separator: "\n")
    }

    private static func go(to stop: (split: Int, pane: Pane?), from split: Int) {
        if let pane = stop.pane { select(pane) }
        if stop.split != split { _ = ghostty("g.focus(t.terminals[\(stop.split)])") }
    }

    static func currentFolder() -> String? {
        let dir = session().map { tmux("display-message", "-p", "-t", $0 + ":", "#{pane_current_path}").out }
            ?? ghostty("return t.focusedTerminal().workingDirectory()")
        return dir.hasPrefix("/") ? dir : nil
    }

    // MARK: Moving around

    static func zoom() {
        // With a single tmux pane there is nothing for tmux to zoom, but it may sit beside other Ghostty splits.
        if let s = session(), tmux("display-message", "-p", "-t", s + ":", "#{window_panes}").out != "1" { _ = tmux("resize-pane", "-Z", "-t", s + ":") }
        else { Keys.press(Keys.enter, [.maskCommand, .maskShift]) }
    }

    static func tab(_ step: Int) {
        guard let w = focusedWindow() else { return }
        let t = tabs(w)
        guard t.items.count > 1 else { return }
        AXUIElementPerformAction(t.items[(t.selected + step + t.items.count) % t.items.count], kAXPressAction as CFString)
    }

    static func window(_ step: Int) {
        let all = windows()
        guard all.count > 1 else { return }
        let i = focusedWindow().flatMap { f in all.firstIndex { CFEqual($0.window, f) } } ?? 0
        focus(all[(i + step + all.count) % all.count])
    }

    /// Everything is one row. Panes first, then the next tab, then the next window, then around again.
    static func agent(_ step: Int) {
        if stepInsideTab(step) { return }
        let t: (items: [AXUIElement], selected: Int) = focusedWindow().map(tabs) ?? ([], 0)
        if let n = Row.next(t.selected, step, count: t.items.count) {
            AXUIElementPerformAction(t.items[n], kAXPressAction as CFString)
        } else if windows().count > 1 {
            window(step)
            Thread.sleep(forTimeInterval: 0.2)
            let there = focusedWindow().map(tabs)?.items ?? []
            if let edge = step > 0 ? there.first : there.last { AXUIElementPerformAction(edge, kAXPressAction as CFString) }
        } else if t.items.count > 1 {
            tab(step)
        }
        Thread.sleep(forTimeInterval: 0.25)
        enterTab(from: step)
    }

    /// Every pane of a tmux session in order, including ones in other tmux windows.
    private static func panes(_ session: String) -> [Pane] {
        tmux("list-panes", "-s", "-t", session, "-F", "#{window_active}#{pane_active} #{window_id} #{pane_id}").out.split(separator: "\n").compactMap {
            let p = $0.split(separator: " ").map(String.init)
            return p.count == 3 ? (p[0] == "11", p[1], p[2]) : nil
        }
    }

    private static func select(_ p: Pane) {
        _ = tmux("select-window", "-t", p.window)
        _ = tmux("select-pane", "-Z", "-t", p.pane)
    }

    private static func stepInsideTab(_ step: Int) -> Bool {
        // Between tmux panes there is no need to ask Ghostty, which is slower.
        if let s = session() {
            let all = panes(s)
            if let at = all.firstIndex(where: \.active), let n = Row.next(at, step, count: all.count) { select(all[n]); return true }
        }
        let s = stops()
        guard let n = Row.next(s.at, step, count: s.all.count) else { return false }
        go(to: s.all[n], from: s.split)
        return true
    }

    /// Arriving from the left lands on the first pane, from the right on the last.
    private static func enterTab(from step: Int) {
        let s = stops()
        if let stop = step > 0 ? s.all.first : s.all.last { go(to: stop, from: s.split) }
    }

    /// Screen position of the middle of the focused pane, so scrolling hits it.
    static func paneCenter() -> CGPoint? {
        guard let w = focusedWindow(), let f = frame(w) else { return nil }
        var x = 0.5
        if let s = session() {
            let n = tmux("display-message", "-p", "-t", s + ":", "#{pane_left} #{pane_width} #{window_width} #{window_zoomed_flag}").out.split(separator: " ").compactMap { Double($0) }
            if n.count == 4, n[2] > 0, n[3] == 0 { x = (n[0] + n[1] / 2) / n[2] }
        }
        return CGPoint(x: f.minX + f.width * x, y: f.midY)
    }

    // MARK: Closing and resuming

    /// The focused pane and its tab, pinned by ID so a later step cannot hit something else.
    struct Here {
        fileprivate let pid: pid_t, tab: String, terminal: String
        /// The focused tmux pane, if any, and every tmux session shown in the tab.
        fileprivate let pane: (id: String, window: String)?, sessions: [String]
        /// Panes in the whole tab, and the agents running in them.
        let panes: Int, agents: Int
        /// Claude or Codex, if one is running in the focused pane.
        let agent: String?
        /// Ghostty asks before closing, but it cannot see inside tmux, so there Open Couch has to.
        var asksForPane: Bool { pane != nil }
        var asksForTab: Bool { !sessions.isEmpty }
    }

    static func here() -> Here? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundleID else { return nil }
        let ids = ghostty("const f=t.focusedTerminal();return [t.id(),f.id(),f.tty()].concat(t.terminals().map(x=>x.tty())).join('\\t')")
            .split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard ids.count > 3 else { return nil }
        let shown = sessionsByTTY()
        let splits = ids.dropFirst(3), sessions = Set(splits.compactMap { shown[$0] })
        var ttys = splits.filter { shown[$0] == nil }, tty = ids[2], pane: (id: String, window: String)?
        for s in sessions {
            for line in tmux("list-panes", "-s", "-t", s, "-F", "#{window_active}#{pane_active} #{pane_tty} #{pane_id} #{window_id}").out.split(separator: "\n") {
                let p = line.split(separator: " ").map(String.init)
                guard p.count == 4 else { continue }
                ttys.append(p[1])
                if p[0] == "11", shown[ids[2]] == s { pane = (p[2], p[3]); tty = p[1] }
            }
        }
        // Never fall through to treating a tmux tab as a plain one.
        if shown[ids[2]] != nil, pane == nil { return nil }
        let short = { (t: String) in t.replacingOccurrences(of: "/dev/", with: "") }
        let agents = Screen.agents(ps: run("/bin/ps", ["-t", ttys.map(short).joined(separator: ","), "-o", "tty=,stat=,comm="]).out)
        return Here(pid: app.processIdentifier, tab: ids[0], terminal: ids[1], pane: pane, sessions: Array(sessions),
                    panes: ttys.count, agents: agents.count, agent: agents[short(tty)])
    }

    /// Outside tmux this goes through Ghostty's own "Close?" dialog. Returns an error to show, or nil.
    static func closePane(_ h: Here) -> String? {
        guard let pane = h.pane else { return perform("close_surface", h) ? nil : "Ghostty couldn't close the pane" }
        guard tmux("kill-pane", "-t", pane.id).ok else { return "tmux couldn't close the pane" }
        _ = tmux("select-layout", "-t", pane.window, "even-horizontal")
        return nil
    }

    /// Ends the tab's tmux sessions too, or their agents would keep running unseen.
    static func closeTab(_ h: Here) -> String? {
        if h.sessions.isEmpty { return perform("close_tab:this", h) ? nil : "Ghostty couldn't close the tab" }
        for s in h.sessions { guard tmux("kill-session", "-t", s).ok else { return "tmux couldn't end the session" } }
        // The tab normally goes away with its session. This is for tabs with something else in them.
        usleep(500_000)
        _ = script("for(const w of g.windows())for(const t of w.tabs())if(t.id()===a[0]){g.closeTab(t);return}", h.pid, h.tab)
        return nil
    }

    /// Runs one of Ghostty's own actions on the pane, as its keyboard shortcut would.
    private static func perform(_ action: String, _ h: Here) -> Bool {
        script("return g.performAction(a[0],{on:g.terminals.byId(a[1])})", h.pid, action, h.terminal).out == "true"
    }

    /// Opens the agent's list of old conversations. Clears a half-written prompt first.
    static func resume() -> String? {
        guard let h = here(), h.agent != nil else { return "No Claude or Codex in this pane" }
        log("resume \(h.agent ?? "") in \(h.pane == nil ? "ghostty" : "tmux")")
        let command = "/resume"
        if let p = h.pane?.id {
            if tmux("display-message", "-p", "-t", p, "#{pane_in_mode}").out == "1" { _ = tmux("send-keys", "-t", p, "-X", "cancel") }
            _ = tmux("send-keys", "-t", p, "-N", "12", "C-u")
        } else { _ = perform("text:" + String(repeating: "\\x15", count: 12), h) }
        usleep(200_000)
        let before = Screen.prompts(screen(h), holding: command)
        if let p = h.pane?.id { _ = tmux("send-keys", "-t", p, "-l", command) } else { _ = perform("text:" + command, h) }
        // Return could answer a question the agent is asking, so press it only once the prompt really holds the command.
        for _ in 0..<20 {
            usleep(120_000)
            guard Screen.prompts(screen(h), holding: command) > before else { continue }
            if let p = h.pane?.id { return tmux("send-keys", "-t", p, "Enter").ok ? nil : "tmux couldn't type" }
            return perform("text:\\r", h) ? nil : "Ghostty couldn't type"
        }
        return "Couldn't type /resume here"
    }

    private static func screen(_ h: Here) -> String {
        if let p = h.pane?.id { return tmux("capture-pane", "-p", "-t", p).out }
        return attr(AXUIElementCreateApplication(h.pid), kAXFocusedUIElementAttribute).flatMap { attr($0 as! AXUIElement, kAXValueAttribute) as? String } ?? ""
    }

    /// Ghostty's own shortcuts. In tmux this changes every pane in the tab.
    static func textSize(_ step: Int) { Keys.press(step > 0 ? Keys.equal : step < 0 ? Keys.minus : Keys.zero, .maskCommand) }

    // MARK: Accessibility

    /// Exactly where typing would land: window (each tab has its own ID), Ghostty split and tmux pane.
    struct Focus {
        fileprivate let window: CGWindowID, element: AXUIElement, pane: String
        func matches(_ o: Focus) -> Bool { window == o.window && CFEqual(element, o.element) && pane == o.pane }
    }

    static func focus() -> Focus? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundleID, let w = focusedWindow(),
              let e = attr(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedUIElementAttribute) else { return nil }
        var id: CGWindowID = 0
        _ = _AXUIElementGetWindow(w, &id)
        let pane = session().map { tmux("display-message", "-p", "-t", $0 + ":", "#{pane_id}").out } ?? ""
        return Focus(window: id, element: e as! AXUIElement, pane: pane)
    }

    /// Only touched from the work queue.
    nonisolated(unsafe) private static var order = WindowOrder()

    private static func attr(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    private static func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == bundleID,
              let v = attr(AXUIElementCreateApplication(app.processIdentifier), kAXFocusedWindowAttribute) else { return nil }
        return (v as! AXUIElement)
    }

    /// Windows of every Ghostty process, because some setups start a separate one per window.
    private static func windows() -> [(app: NSRunningApplication, window: AXUIElement, id: CGWindowID)] {
        let all = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).flatMap { app -> [(app: NSRunningApplication, window: AXUIElement, id: CGWindowID)] in
            (attr(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { w in
                guard attr(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
                var id: CGWindowID = 0
                _ = _AXUIElementGetWindow(w, &id)
                return (app, w, id)
            }
        }
        return order.sort(all.map { w in
            let f = frame(w.window) ?? .zero
            return .init(id: w.id, pid: w.app.processIdentifier, frame: [Int(f.minX), Int(f.minY), Int(f.width), Int(f.height)])
        }).map { all[$0] }
    }

    private static func focus(_ w: (app: NSRunningApplication, window: AXUIElement, id: CGWindowID)) {
        AXUIElementPerformAction(w.window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(w.window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(w.app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private static func tabs(_ w: AXUIElement) -> (items: [AXUIElement], selected: Int) {
        let kids = attr(w, kAXChildrenAttribute) as? [AXUIElement] ?? []
        guard let group = kids.first(where: { attr($0, kAXRoleAttribute) as? String == kAXTabGroupRole }) else { return ([], 0) }
        let items = attr(group, kAXTabsAttribute) as? [AXUIElement] ?? []
        return (items, items.firstIndex { (attr($0, kAXValueAttribute) as? NSNumber)?.boolValue == true } ?? 0)
    }

    private static func frame(_ w: AXUIElement) -> CGRect? {
        guard let p = attr(w, kAXPositionAttribute), let s = attr(w, kAXSizeAttribute) else { return nil }
        var o = CGPoint.zero, z = CGSize.zero
        AXValueGetValue(p as! AXValue, .cgPoint, &o); AXValueGetValue(s as! AXValue, .cgSize, &z)
        return CGRect(origin: o, size: z)
    }
}
