import XCTest
@testable import CouchCore

final class BrowserHandsTests: XCTestCase {
    let game = "Space Race - Google Chrome", page = "Inbox - Google Chrome"

    override func setUp() { UserDefaults.standard.set(["Space Race", ""], forKey: "games") }
    override func tearDown() { UserDefaults.standard.removeObject(forKey: "games") }

    func testGamesGetTheControllerAndOtherPagesTheMouse() {
        var h = BrowserHands()
        XCTAssertFalse(h.see(title: page)); XCTAssertTrue(h.mouse)
        XCTAssertTrue(h.see(title: game)); XCTAssertFalse(h.mouse)
        XCTAssertFalse(h.see(title: "")); XCTAssertFalse(h.mouse, "a page without a title yet changes nothing")
        XCTAssertTrue(h.see(title: page)); XCTAssertTrue(h.mouse)
        XCTAssertFalse(BrowserHands.isGame("Review of Space Race"))
        UserDefaults.standard.removeObject(forKey: "games")
        XCTAssertFalse(BrowserHands.isGame(game), "no games until the user lists some")
    }

    func testTouchpadChoiceStandsUntilThePageChanges() {
        var h = BrowserHands()
        _ = h.see(title: game); h.toggle()
        XCTAssertFalse(h.see(title: game)); XCTAssertTrue(h.mouse)
        XCTAssertFalse(h.see(title: page)); XCTAssertTrue(h.mouse)
        h.toggle()
        XCTAssertFalse(h.see(title: page)); XCTAssertFalse(h.mouse, "a page handed over by hand keeps the controller")
    }
}
