import XCTest
@testable import CouchCore

final class ScreenTests: XCTestCase {
    func testFindsForegroundAgents() {
        let ps = """
        ttys002  Ss   zsh
        ttys002  S+   claude
        ttys004  S+   /Users/x/My Apps/codex
        ttys006  S    claude
        ttys008  S+   tmux
        """
        XCTAssertEqual(Screen.agents(ps: ps), ["ttys002": "Claude", "ttys004": "Codex"])
    }

    func testCountsOnlyPromptsHoldingExactlyTheCommand() {
        XCTAssertEqual(Screen.prompts("❯\u{a0}/resume  \n› /resume  resume a saved chat\n› /resume\n│ > /resume   │", holding: "/resume"), 3)
        XCTAssertEqual(Screen.prompts("❯ fix it /resume\nrun /resume\n❯ 1. Yes\n❯", holding: "/resume"), 0)
    }
}
