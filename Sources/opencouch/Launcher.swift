import CouchCore
import Foundation

enum Agent: String {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "Codex" }
    /// What to run, from the settings `claudeCommand` and `codexCommand`. Plain by default, so agents ask for permission as usual.
    var command: String { Launch.setting(UserDefaults.standard.string(forKey: rawValue + "Command"), or: rawValue) }
}

enum Launcher {
    /// The setting `repoFolder`.
    static var root: String { (Launch.setting(UserDefaults.standard.string(forKey: "repoFolder"), or: "~/code") as NSString).expandingTildeInPath }

    /// Repos in `root`, last touched first: git activity, or a message in Claude or Codex. Worktrees are left out.
    static func repos() -> [String] {
        let codex = codexFolders()
        return ((try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [])
            .filter {
                // In a worktree `.git` is a file, not a folder.
                var folder: ObjCBool = false
                return !$0.hasPrefix(".") && FileManager.default.fileExists(atPath: "\(root)/\($0)/.git", isDirectory: &folder) && folder.boolValue
            }
            .map { name -> (String, Date) in
                let dir = "\(root)/\(name)"
                let inCodex = codex.filter { $0.dir == dir || $0.dir.hasPrefix(dir + "/") }.map(\.at).max() ?? .distantPast
                return (name, max(changed(dir + "/.git/logs/HEAD"), lastClaude(dir), inCodex))
            }
            .sorted { $0.1 > $1.1 }.map(\.0)
    }

    private static func changed(_ path: String) -> Date {
        (try? FileManager.default.attributesOfItem(atPath: path)[.modificationDate] as? Date) ?? .distantPast
    }

    /// Claude appends to a session's file on every message.
    private static func lastClaude(_ dir: String) -> Date {
        let slug = String(dir.map { $0.isASCII && ($0.isLetter || $0.isNumber) ? $0 : "-" })
        let folder = NSHomeDirectory() + "/.claude/projects/" + slug
        return ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
            .filter { $0.hasSuffix(".jsonl") }.map { changed(folder + "/" + $0) }.max() ?? .distantPast
    }

    private static func codexFolders() -> [(dir: String, at: Date)] {
        let home = NSHomeDirectory() + "/.codex/"
        // The number in the file name goes up when Codex changes its format.
        let newest = ((try? FileManager.default.contentsOfDirectory(atPath: home)) ?? [])
            .filter { $0.hasPrefix("state_") && $0.hasSuffix(".sqlite") }.max { changed(home + $0) < changed(home + $1) }
        guard let newest else { return [] }
        // While Codex is closed its write-ahead files are gone, and SQLite then refuses a plain read-only open.
        let open = FileManager.default.fileExists(atPath: home + newest + "-wal")
        let r = run("/usr/bin/sqlite3", ["-readonly", "-separator", "\t", "file:\(home)\(newest)\(open ? "" : "?immutable=1")", "select max(updated_at), cwd from threads group by cwd"])
        if !r.ok { log("repos: cannot read Codex history") }
        return r.out
            .split(separator: "\n").compactMap {
                let p = $0.split(separator: "\t", maxSplits: 1)
                guard p.count == 2, let t = Double(p[0]) else { return nil }
                return (String(p[1]), Date(timeIntervalSince1970: t))
            }
    }

    /// Opens in the folder of the focused terminal.
    static func openHere(_ agent: Agent, newTab: Bool) -> String? {
        open(agent, dir: Terminal.currentFolder() ?? root, newTab: newTab)
    }

    /// Returns an error to show, or nil.
    static func open(_ agent: Agent, dir: String, newTab: Bool) -> String? {
        let session = newTab ? nil : Terminal.session()
        log("open \(agent.rawValue) \(newTab ? "tab" : session != nil ? "tmux pane" : "ghostty split")")
        if let session {
            guard Terminal.tmux("split-window", "-h", "-t", session + ":", "-c", dir, Launch.pane(agent.command)).ok else { return "tmux couldn't open a pane" }
            _ = Terminal.tmux("select-layout", "-t", session + ":", "even-horizontal")
            return nil
        }
        // Typed into a normal shell, not set as the command: those terminals linger after the agent ends.
        let input = newTab ? Launch.tab(agent.command, dir: dir, tmux: Terminal.installedTmux) : agent.command + "\n"
        let place = newTab ? """
            if (count of windows) is 0 then
            new window with configuration c
            else
            new tab in front window with configuration c
            end if
            """ : "split (focused terminal of selected tab of front window) direction right with configuration c"
        let r = Terminal.osascript("""
            on run argv
            tell application "Ghostty"
            set c to new surface configuration
            set initial working directory of c to item 1 of argv
            set initial input of c to item 2 of argv
            \(place)
            end tell
            end run
            """, [dir, input])
        return r.ok ? nil : "Ghostty couldn't open a \(newTab ? "tab" : "pane")"
    }
}
