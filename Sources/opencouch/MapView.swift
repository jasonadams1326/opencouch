import AppKit
import SwiftUI

/// Picture of the controller with every button labelled.
struct MapView: View {
    private struct Label { let key: String, text: String, at: CGPoint, side: Side, line: [CGPoint] }
    private enum Side { case left, right, middle }
    private typealias P = CGPoint

    private static let red = Color(red: 1, green: 0.32, blue: 0.28), green = Color(red: 0.25, green: 0.81, blue: 0.5)
    private static let yellow = Color(red: 1, green: 0.73, blue: 0.22), blue = Color(red: 0.29, green: 0.58, blue: 1)
    private static let purple = Color(red: 0.71, green: 0.55, blue: 1), pink = Color(red: 1, green: 0.56, blue: 0.78)
    private static let ink = Color(red: 0.07, green: 0.08, blue: 0.11)

    private var labels: [Label] {
        [
            Label(key: "Create", text: "Start / stop talking", at: P(x: 430, y: 60), side: .middle, line: [P(x: 470, y: 95), P(x: 470, y: 232)]),
            Label(key: "Options", text: "Main menu", at: P(x: 740, y: 60), side: .middle, line: [P(x: 730, y: 95), P(x: 730, y: 232)]),
            Label(key: "L2", text: "Hold for new pane or tab", at: P(x: 225, y: 130), side: .left, line: [P(x: 235, y: 130), P(x: 355, y: 174)]),
            Label(key: "R2", text: "Hold to talk", at: P(x: 975, y: 130), side: .right, line: [P(x: 965, y: 130), P(x: 845, y: 174)]),
            Label(key: "△", text: "New tab, any repo", at: P(x: 975, y: 250), side: .right, line: [P(x: 965, y: 250), P(x: 842, y: 254)]),
            Label(key: "○", text: "Stop / no", at: P(x: 975, y: 312), side: .right, line: [P(x: 965, y: 312), P(x: 888, y: 302)]),
            Label(key: "✕", text: "Send / yes", at: P(x: 975, y: 374), side: .right, line: [P(x: 965, y: 374), P(x: 842, y: 350)]),
            Label(key: "Right stick", text: "Scroll", at: P(x: 975, y: 505), side: .right, line: [P(x: 965, y: 505), P(x: 758, y: 418)]),
            Label(key: "Left stick", text: "← → next thing    ↑ ↓ menus", at: P(x: 225, y: 470), side: .left, line: [P(x: 235, y: 470), P(x: 442, y: 415)]),
            Label(key: "Press left stick", text: "Resume a conversation", at: P(x: 225, y: 545), side: .left, line: [P(x: 235, y: 545), P(x: 456, y: 435)]),
            Label(key: "Press right stick", text: "Close pane or tab", at: P(x: 975, y: 570), side: .right, line: [P(x: 965, y: 570), P(x: 742, y: 436)]),
            Label(key: "PS", text: "Other windows, and back", at: P(x: 600, y: 540), side: .middle, line: [P(x: 600, y: 508), P(x: 600, y: 374)]),
            Label(key: "L1", text: "Focus pane, + D-pad text size", at: P(x: 225, y: 200), side: .left, line: [P(x: 235, y: 200), P(x: 350, y: 209)]),
            Label(key: "D-pad", text: "Arrow keys", at: P(x: 225, y: 310), side: .left, line: [P(x: 235, y: 310), P(x: 334, y: 300)]),
            Label(key: "R1", text: "Auto-send on / off", at: P(x: 975, y: 190), side: .right, line: [P(x: 965, y: 190), P(x: 850, y: 209)]),
            Label(key: "□", text: "Clear prompt", at: P(x: 975, y: 438), side: .right, line: [P(x: 965, y: 438), P(x: 774, y: 372), P(x: 774, y: 322)]),
        ]
    }

    private func color(_ key: String) -> Color {
        switch key {
        case "R2", "Create": return Self.red
        case "✕": return Self.green
        case "○": return Self.yellow
        case "△": return Self.pink
        case "Left stick": return Self.blue
        case "Right stick": return Self.purple
        default: return Color(red: 0.17, green: 0.2, blue: 0.27)
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            Text("All buttons").font(.system(size: 28, weight: .bold))
            Canvas { g, _ in g.translateBy(x: 80, y: 0); draw(g) }.frame(width: 1360, height: 605)
            Text("Hold L2, aim a stick, let go    ✕ Claude pane    △ Claude tab    □ Codex pane    ○ Codex tab").font(.system(size: 20, weight: .semibold))
            Text("Light bar:  red = recording    green = auto-send on    blue = auto-send off").font(.system(size: 18)).opacity(0.75)
            Text("✕ close    ○ back to menu").font(.system(size: 18)).opacity(0.75)
        }
        .foregroundStyle(.white).padding(26).background(Self.ink.opacity(0.98), in: RoundedRectangle(cornerRadius: 20))
    }

    private func draw(_ g: GraphicsContext) {
        func box(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ key: String) {
            g.fill(Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r), with: .color(color(key)))
        }
        func disc(_ x: Double, _ y: Double, _ r: Double, _ key: String) { box(x - r, y - r, 2 * r, 2 * r, r, key) }

        box(355, 158, 90, 34, 14, "L2"); box(755, 158, 90, 34, 14, "R2")
        box(350, 198, 100, 24, 8, "L1"); box(750, 198, 100, 24, 8, "R1")
        var body = Path()
        body.move(to: P(x: 370, y: 215)); body.addLine(to: P(x: 830, y: 215))
        body.addCurve(to: P(x: 940, y: 350), control1: P(x: 900, y: 215), control2: P(x: 925, y: 270))
        body.addCurve(to: P(x: 895, y: 545), control1: P(x: 958, y: 445), control2: P(x: 950, y: 545))
        body.addCurve(to: P(x: 775, y: 455), control1: P(x: 845, y: 545), control2: P(x: 825, y: 455))
        body.addLine(to: P(x: 425, y: 455))
        body.addCurve(to: P(x: 305, y: 545), control1: P(x: 375, y: 455), control2: P(x: 355, y: 545))
        body.addCurve(to: P(x: 260, y: 350), control1: P(x: 250, y: 545), control2: P(x: 242, y: 445))
        body.addCurve(to: P(x: 370, y: 215), control1: P(x: 275, y: 270), control2: P(x: 300, y: 215))
        g.fill(body, with: .color(Color(red: 0.87, green: 0.9, blue: 0.93)))

        for l in labels {
            var p = Path(); p.addLines(l.line)
            g.stroke(p, with: .color(Color(red: 0.2, green: 0.46, blue: 0.86)), lineWidth: 2.5)
            let key = Text(l.key).font(.system(size: 17)).foregroundColor(.white.opacity(0.65)), text = Text(l.text).font(.system(size: 21, weight: .bold)).foregroundColor(.white)
            let a: UnitPoint = l.side == .left ? .trailing : l.side == .right ? .leading : .center
            g.draw(key, at: P(x: l.at.x, y: l.at.y - 13), anchor: a); g.draw(text, at: P(x: l.at.x, y: l.at.y + 12), anchor: a)
        }

        box(500, 222, 200, 110, 16, "Touchpad")
        do {
            g.draw(Text("Touchpad").font(.system(size: 16)).foregroundColor(.white.opacity(0.65)), at: P(x: 600, y: 264))
            g.draw(Text("Agent mode").font(.system(size: 20, weight: .bold)).foregroundColor(.white), at: P(x: 600, y: 288))
        }
        box(462, 226, 16, 32, 8, "Create"); box(722, 226, 16, 32, 8, "Options")
        box(334, 286, 80, 28, 5, "D-pad"); box(360, 260, 28, 80, 5, "D-pad")
        disc(480, 400, 42, "Left stick"); disc(720, 400, 42, "Right stick"); disc(600, 362, 12, "PS")
        for (k, x, y) in [("△", 820.0, 254.0), ("○", 866, 300), ("✕", 820, 346), ("□", 774, 300)] {
            disc(x, y, 22, k)
            g.draw(Text(k).font(.system(size: 22, weight: .bold)).foregroundColor(k == "□" ? .white : Self.ink), at: P(x: x, y: y))
        }
    }

    /// Writes the map to a PNG, so it can be checked without showing it on screen.
    @MainActor static func render(_ view: some View, to path: String) -> Bool {
        let r = ImageRenderer(content: view); r.scale = 1
        guard let i = r.cgImage, let d = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: path))) != nil
    }
}
