import AppKit
import ApplicationServices

/// Open windows of every other app, so the controller can jump to a browser or game.
enum Windows {
    struct Item { let app: NSRunningApplication, window: AXUIElement, title: String }

    /// Apps that can open web links, plus Chromium builds used for testing.
    static func isBrowser(_ app: NSRunningApplication) -> Bool {
        guard let id = app.bundleIdentifier else { return false }
        return browsers.contains(id) || id.hasPrefix("com.google.chrome.for.testing") || id == "org.chromium.Chromium"
    }

    private static let browsers = Set(NSWorkspace.shared.urlsForApplications(toOpen: URL(string: "https://example.com")!).compactMap { Bundle(url: $0)?.bundleIdentifier })
        .subtracting([Terminal.bundleID])

    /// Most recently used first. Call off the main thread: a hung app can make this slow.
    static func others() -> [Item] {
        let info = CGWindowListCopyWindowInfo([.excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var rank: [pid_t: Int] = [:]
        for (i, w) in info.enumerated() where w[kCGWindowLayer as String] as? Int == 0 {
            if let pid = w[kCGWindowOwnerPID as String] as? pid_t, rank[pid] == nil { rank[pid] = i }
        }
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && !$0.isTerminated && $0.bundleIdentifier != Terminal.bundleID }
            .sorted { (rank[$0.processIdentifier] ?? .max) < (rank[$1.processIdentifier] ?? .max) }
            .flatMap(windows)
    }

    private static func windows(_ app: NSRunningApplication) -> [Item] {
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.3)
        return (get(e, kAXWindowsAttribute) as? [AXUIElement] ?? []).compactMap { w in
            AXUIElementSetMessagingTimeout(w, 0.3)
            guard get(w, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole else { return nil }
            let name = app.localizedName ?? "App"
            let title = (get(w, kAXTitleAttribute) as? String ?? "").replacingOccurrences(of: " - " + name, with: "")
            return Item(app: app, window: w, title: title.isEmpty || title == name ? name : "\(name):  \(title)")
        }
    }

    /// Title of the app's focused window, which in a browser is the page's. Empty if unknown. Call off the main thread.
    static func frontTitle(_ app: NSRunningApplication) -> String {
        let e = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(e, 0.3)
        guard let w = get(e, kAXFocusedWindowAttribute) else { return "" }
        return get(w as! AXUIElement, kAXTitleAttribute) as? String ?? ""
    }

    static func show(_ i: Item) {
        if (get(i.window, kAXMinimizedAttribute) as? NSNumber)?.boolValue == true {
            AXUIElementSetAttributeValue(i.window, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        }
        AXUIElementPerformAction(i.window, kAXRaiseAction as CFString)
        AXUIElementSetAttributeValue(i.window, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(AXUIElementCreateApplication(i.app.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    }

    private static func get(_ e: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
}
