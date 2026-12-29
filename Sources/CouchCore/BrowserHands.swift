import Foundation

/// Who has the controller while a browser is in front: Open Couch as a mouse, or the page.
public struct BrowserHands {
    public private(set) var mouse = true
    private var inGame = false

    /// How the page titles of the user's own controller games start. Set with `defaults write`, see the README.
    static var games: [String] { UserDefaults.standard.stringArray(forKey: "games") ?? [] }

    public init() {}

    public static func isGame(_ title: String) -> Bool { games.contains { !$0.isEmpty && title.hasPrefix($0) } }

    /// Hands over on arriving at a game and takes back on leaving it. In between the touchpad's choice stands.
    /// Returns whether anything changed. An empty title means the page is still loading.
    public mutating func see(title: String) -> Bool {
        let game = Self.isGame(title)
        guard !title.isEmpty, game != inGame else { return false }
        inGame = game
        defer { mouse = !game }
        return mouse == game
    }

    public mutating func toggle() { mouse.toggle() }
}
