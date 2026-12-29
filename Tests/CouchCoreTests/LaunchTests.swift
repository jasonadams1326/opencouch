import XCTest
@testable import CouchCore

final class LaunchTests: XCTestCase {
    /// What zsh and bash make of a line, one word per line, with no shell setup.
    func words(_ line: String, _ shell: String) throws -> [String] {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: shell)
        p.arguments = ["-c", "printf '%s\\n' " + line]
        p.standardOutput = pipe
        try p.run()
        let out = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: out, as: UTF8.self).split(separator: "\n").map(String.init)
    }

    func testTabSurvivesQuotesAndSpaces() throws {
        let command = "claude --append-system-prompt 'be brief'", dir = "/tmp/it's a repo"
        let line = Launch.tab(command, dir: dir, tmux: "/opt/homebrew/bin/tmux").trimmingCharacters(in: .newlines)
        for shell in ["/bin/zsh", "/bin/bash"] {
            let w = try words(line, shell)
            XCTAssertEqual(w, ["exec", "/opt/homebrew/bin/tmux", "new-session", "-c", dir, Launch.pane(command), ";", "set", "set-titles", "on", ";", "set", "set-titles-string", Launch.title])
            XCTAssertEqual(try words(w[5], shell), ["zsh", "-ic", command + "; exec zsh -i"])
        }
    }

    func testWithoutTmuxTheTabJustRunsTheAgent() {
        XCTAssertEqual(Launch.tab("claude", dir: "/tmp", tmux: nil), "claude\n")
    }

    func testEmptySettingMeansDefault() {
        XCTAssertEqual(Launch.setting(nil, or: "claude"), "claude")
        XCTAssertEqual(Launch.setting("  ", or: "claude"), "claude")
        XCTAssertEqual(Launch.setting("cc", or: "claude"), "cc")
    }
}
