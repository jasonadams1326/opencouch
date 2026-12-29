import AppKit
import CouchCore
import SwiftUI

struct Menu {
    struct Row { let title: String; let pick: () -> Void }
    var title: String
    var rows: [Row]
    var footer: [String]
    /// Replaces picking the selected row.
    var cross: (() -> Void)?
    var triangle: (() -> Void)?
    /// Replaces moving the selection. Shown low, so the text behind it can be seen changing.
    var step: ((Int) -> Void)?
    var square: (() -> Void)?
    /// Where Circle goes. Nil closes the menu.
    var back: (() -> Void)?
    var selected = 0
    /// Shows the button map instead of rows.
    var map = false
    /// Shows the wheel with this slice lit instead of rows.
    var wheel: Direction?
    /// Shows what the buttons do in a browser instead of rows.
    var mouseHelp = false
}

/// Panels that float over Ghostty without taking keyboard focus from it.
final class Overlay {
    private let menuPanel = Overlay.panel(), hudPanel = Overlay.panel()
    private var hideHUD: DispatchWorkItem?

    private static func panel() -> NSPanel {
        let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        p.level = .statusBar; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        return p
    }

    func show(_ menu: Menu?) {
        guard let menu else { return menuPanel.orderOut(nil) }
        let center = { (s: NSRect, z: NSSize) in NSPoint(x: s.midX - z.width / 2, y: s.midY - z.height / 2) }
        if menu.mouseHelp { return present(menuPanel, MouseHelpView(), center) }
        if let aim = menu.wheel { return present(menuPanel, WheelView(aim: aim, held: false), center) }
        if menu.map { return present(menuPanel, MapView().fixedSize(), center) }
        present(menuPanel, MenuView(menu: menu)) { s, z in menu.step == nil ? center(s, z) : NSPoint(x: s.midX - z.width / 2, y: s.minY + 60) }
    }

    func hud(_ text: String, _ color: Color, seconds: Double? = 1.6) {
        hideHUD?.cancel()
        present(hudPanel, HUDView(text: text, color: color)) { s, z in NSPoint(x: s.midX - z.width / 2, y: s.minY + 60) }
        guard let seconds else { return }
        let w = DispatchWorkItem { [weak self] in self?.hudPanel.orderOut(nil) }
        hideHUD = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func wheel(_ aim: Direction?) {
        hideHUD?.cancel()
        present(hudPanel, WheelView(aim: aim)) { s, z in NSPoint(x: s.midX - z.width / 2, y: s.midY - z.height / 2) }
    }

    func clearHUD() { hideHUD?.cancel(); hudPanel.orderOut(nil) }

    private func present<V: View>(_ p: NSPanel, _ v: V, _ place: (NSRect, NSSize) -> NSPoint) {
        let host = NSHostingView(rootView: v), size = host.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        let fit = min(1, (screen.width - 20) / size.width, (screen.height - 20) / size.height)
        let shown = NSSize(width: size.width * fit, height: size.height * fit)
        p.contentView = fit < 1 ? NSHostingView(rootView: v.scaleEffect(fit).frame(width: shown.width, height: shown.height)) : host
        p.setFrame(NSRect(origin: place(screen, shown), size: shown), display: true)
        p.orderFrontRegardless()
    }
}

private let ink = Color(red: 0.07, green: 0.08, blue: 0.11)

struct MenuView: View {
    let menu: Menu
    var body: some View {
        let n = 10, first = max(0, min(menu.selected - n / 2, menu.rows.count - n))
        VStack(alignment: .leading, spacing: 4) {
            Text(menu.title).font(.system(size: 26, weight: .bold)).padding(.horizontal, 16).padding(.bottom, 8)
            ForEach(Array(menu.rows.enumerated()).dropFirst(first).prefix(n), id: \.offset) { i, row in
                Text(row.title).font(.system(size: 26, weight: i == menu.selected ? .bold : .regular)).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.vertical, 8)
                    .foregroundStyle(i == menu.selected ? ink : .white)
                    .background(i == menu.selected ? Color(red: 0.29, green: 0.58, blue: 1) : .clear, in: RoundedRectangle(cornerRadius: 10))
            }
            HStack(spacing: 26) { ForEach(menu.footer, id: \.self) { Text($0).fixedSize() } }
                .font(.system(size: 19)).foregroundStyle(.white.opacity(0.75)).padding(.horizontal, 16).padding(.top, 12)
        }
        .foregroundStyle(.white).padding(22).frame(minWidth: 620, maxWidth: 1000).background(ink.opacity(0.97), in: RoundedRectangle(cornerRadius: 20))
    }
}

struct MouseHelpView: View {
    private let rows = [("Left stick", "Move the pointer"), ("Right stick", "Scroll"), ("✕", "Click, hold to drag"), ("□", "Right-click"), ("○", "Back a page"), ("△", "Enter"),
                        ("L1 / R1", "Previous / next tab"), ("D-pad", "Arrow keys"), ("R2 / Create", "Talk"), ("Touchpad", "Let the page use the controller"), ("PS", "Back to Ghostty")]
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Buttons in a browser").font(.system(size: 26, weight: .bold)).padding(.bottom, 6)
            ForEach(rows, id: \.0) { key, text in
                HStack(spacing: 20) {
                    Text(key).font(.system(size: 20, weight: .bold)).frame(width: 150, height: 38).background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 10))
                    Text(text).font(.system(size: 23, weight: .semibold))
                }
            }
            Text("✕ close    ○ back to menu").font(.system(size: 18)).opacity(0.75).padding(.top, 8)
        }
        .foregroundStyle(.white).fixedSize().padding(26).background(ink.opacity(0.98), in: RoundedRectangle(cornerRadius: 20))
    }
}

private struct HUDView: View {
    let text: String, color: Color
    var body: some View {
        HStack(spacing: 14) { Circle().fill(color).frame(width: 18, height: 18); Text(text).font(.system(size: 24, weight: .semibold)).foregroundStyle(.white) }
            .fixedSize().padding(.horizontal, 26).padding(.vertical, 15).background(ink.opacity(0.95), in: Capsule())
    }
}
