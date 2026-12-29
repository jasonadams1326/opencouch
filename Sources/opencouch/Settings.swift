import AppKit
import CouchCore

/// Menu bar > Settings: what to run for each agent, and where the repos are. An empty field means the default shown in it.
@MainActor enum Settings {
    private static let fields = [(key: "claudeCommand", label: "Claude", standard: "claude"), (key: "codexCommand", label: "Codex", standard: "codex"), (key: "repoFolder", label: "Repos folder", standard: "~/code")]

    private static func make() -> (alert: NSAlert, inputs: [NSTextField]) {
        let inputs = fields.map { f in
            let t = NSTextField(string: UserDefaults.standard.string(forKey: f.key) ?? "")
            t.placeholderString = f.standard
            t.setAccessibilityLabel(f.label)
            t.widthAnchor.constraint(equalToConstant: 300).isActive = true
            return t
        }
        let grid = NSGridView(views: zip(fields, inputs).map { [NSTextField(labelWithString: $0.label), $1] })
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.frame.size = grid.fittingSize

        let alert = NSAlert()
        alert.messageText = "Open Couch settings"
        alert.informativeText = "Type the command that starts each agent. Your own aliases from ~/.zshrc and flags work too. Leave a field empty for the default."
        alert.accessoryView = grid
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = inputs[0]
        return (alert, inputs)
    }

    /// For `--render settings`.
    static func render(to path: String) -> Bool {
        let alert = make().alert
        alert.layout()
        guard let v = alert.window.contentView, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) else { return false }
        v.cacheDisplay(in: v.bounds, to: rep)
        return (try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))) != nil
    }

    static func show() {
        let (alert, inputs) = make()
        addEditMenu()
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        for (f, input) in zip(fields, inputs) {
            let v = Launch.setting(input.stringValue, or: "")
            if v.isEmpty { UserDefaults.standard.removeObject(forKey: f.key) } else { UserDefaults.standard.set(v, forKey: f.key) }
        }
    }

    /// A menu bar app has no Edit menu, and without one ⌘V does nothing in a text field.
    private static func addEditMenu() {
        guard NSApp.mainMenu == nil else { return }
        let edit = NSMenu(title: "Edit"), item = NSMenuItem(), main = NSMenu()
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        item.submenu = edit; main.addItem(item); NSApp.mainMenu = main
    }
}
