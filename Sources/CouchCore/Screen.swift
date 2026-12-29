/// Reads what `ps` and a terminal's screen say about the agents in them.
public enum Screen {
    /// Which terminals have Claude or Codex in the foreground, from `ps -o tty=,stat=,comm=`.
    public static func agents(ps: String) -> [String: String] {
        var found: [String: String] = [:]
        for line in ps.split(separator: "\n") {
            let p = line.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard p.count == 3, p[1].contains("+") else { continue }
            let name = p[2].split(separator: "/").last.map { $0.trimmingPrefix(while: \.isWhitespace) }.map(String.init) ?? ""
            if name == "claude" { found[String(p[0])] = "Claude" } else if name == "codex" { found[String(p[0])] = "Codex" }
        }
        return found
    }

    /// How many prompts on screen hold exactly this text. Old ones in the conversation count too, so compare before and after typing.
    public static func prompts(_ screen: String, holding text: String) -> Int {
        screen.split(whereSeparator: \.isNewline).filter {
            let words = $0.split { $0.isWhitespace || $0 == "│" }
            return words.count == 2 && ["❯", "›", ">"].contains(words[0]) && words[1] == text
        }.count
    }
}
