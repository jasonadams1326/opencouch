import CouchCore
import SwiftUI

/// Weapon wheel for starting agents, from L2 or the main menu. Slices sit where the matching face buttons are.
struct WheelView: View {
    let aim: Direction?
    /// True while L2 is held: letting go picks, and face buttons work directly. Otherwise X picks and Circle goes back.
    var held = true

    private struct Slice { let at: Direction, key: String, who: String, place: String, color: Color, angle: Double }
    private let slices = [
        Slice(at: .up, key: "△", who: "Claude", place: "tab", color: Color(red: 1, green: 0.56, blue: 0.78), angle: -90),
        Slice(at: .right, key: "○", who: "Codex", place: "tab", color: Color(red: 1, green: 0.73, blue: 0.22), angle: 0),
        Slice(at: .down, key: "✕", who: "Claude", place: "pane", color: Color(red: 0.25, green: 0.81, blue: 0.5), angle: 90),
        Slice(at: .left, key: "□", who: "Codex", place: "pane", color: Color(red: 0.71, green: 0.55, blue: 1), angle: 180),
    ]
    private let ink = Color(red: 0.07, green: 0.08, blue: 0.11)

    var body: some View {
        Canvas { g, size in
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            for s in slices {
                let on = s.at == aim, outer = on ? 268.0 : 250.0, a = Angle.degrees(s.angle - 43.5), b = Angle.degrees(s.angle + 43.5)
                var p = Path()
                p.addArc(center: c, radius: outer, startAngle: a, endAngle: b, clockwise: false)
                p.addArc(center: c, radius: 92, startAngle: b, endAngle: a, clockwise: true)
                p.closeSubpath()
                g.fill(p, with: .color(on ? s.color : ink.opacity(0.94)))
                g.stroke(p, with: .color(s.color.opacity(on ? 1 : 0.55)), lineWidth: 3)
                let r = 174.0, m = CGPoint(x: c.x + r * cos(s.angle * .pi / 180), y: c.y + r * sin(s.angle * .pi / 180)), text = on ? ink : Color.white
                if held { g.draw(Text(s.key).font(.system(size: 24, weight: .bold)).foregroundColor(on ? ink : s.color), at: CGPoint(x: m.x, y: m.y - 34)) }
                g.draw(Text(s.who).font(.system(size: 28, weight: .bold)).foregroundColor(text), at: CGPoint(x: m.x, y: m.y))
                g.draw(Text(s.place).font(.system(size: 24, weight: .semibold)).foregroundColor(text), at: CGPoint(x: m.x, y: m.y + 32))
            }
            g.fill(Path(ellipseIn: CGRect(x: c.x - 82, y: c.y - 82, width: 164, height: 164)), with: .color(ink.opacity(0.94)))
            g.draw(Text(!held ? "✕ start" : aim == nil ? "Aim a stick" : "Let go of L2").font(.system(size: 21, weight: .bold)).foregroundColor(.white), at: CGPoint(x: c.x, y: c.y - 12))
            g.draw(Text(!held ? "○ back" : aim == nil ? "to pick" : "to start").font(.system(size: 18)).foregroundColor(.white.opacity(0.75)), at: CGPoint(x: c.x, y: c.y + 14))
        }
        .frame(width: 550, height: 550)
    }
}
