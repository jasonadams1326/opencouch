import Foundation


/// The shell text that starts an agent. Relies on nothing in the user's own shell setup.
public enum Launch {
    public static func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// For tmux: runs the command in an interactive zsh, so aliases and PATH from ~/.zshrc work, and leaves a shell behind when the agent ends.
    public static func pane(_ command: String) -> String { "zsh -ic " + quote(command + "; exec zsh -i") }

    /// The tab's name: its folder, then what the agent says it is doing. Leaves out tmux's default title, the computer's name, and Codex's, the folder again.
    static let title = "#{b:pane_current_path}#{?#{||:#{==:#{pane_title},#{host}},#{==:#{pane_title},#{b:pane_current_path}}},, #{pane_title}}"

    /// Typed into a new tab. With tmux the tab becomes a session, so later panes can join it.
    public static func tab(_ command: String, dir: String, tmux: String?) -> String {
        guard let tmux else { return command + "\n" }
        return "exec \(quote(tmux)) new-session -c \(quote(dir)) \(quote(pane(command))) \\; set set-titles on \\; set set-titles-string \(quote(title))\n"
    }

    /// A setting left empty means the default.
    public static func setting(_ value: String?, or fallback: String) -> String {
        let v = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return v.isEmpty ? fallback : v
    }
}
