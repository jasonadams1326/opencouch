import CoreGraphics
import Foundation

enum Keys {
    static let enter: CGKeyCode = 36, escape: CGKeyCode = 53, tab: CGKeyCode = 48, u: CGKeyCode = 32, rightBracket: CGKeyCode = 30, leftBracket: CGKeyCode = 33
    static let equal: CGKeyCode = 24, minus: CGKeyCode = 27, zero: CGKeyCode = 29
    static let up: CGKeyCode = 126, down: CGKeyCode = 125, left: CGKeyCode = 123, right: CGKeyCode = 124
    private static let source = CGEventSource(stateID: .hidSystemState)

    static func press(_ key: CGKeyCode, _ flags: CGEventFlags = []) {
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            e?.flags = flags
            e?.post(tap: .cghidEventTap)
        }
    }

    /// Left Control is Wispr Flow's push-to-talk key.
    static func holdControl(_ down: Bool) {
        let e = CGEvent(keyboardEventSource: source, virtualKey: 59, keyDown: down)
        e?.type = .flagsChanged
        e?.flags = down ? CGEventFlags(rawValue: CGEventFlags.maskControl.rawValue | 0x1) : []
        e?.post(tap: .cghidEventTap)
    }

    static func scroll(_ pixels: Int32) {
        CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1, wheel1: pixels, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    }

    // MARK: Mouse

    private static var pointer = CGPoint.zero
    private static var held = false
    private static var lastClick = (at: Date.distantPast, where: CGPoint.zero, count: 0)

    /// Keeps fractions of a point between calls, so slow movement is not lost to rounding.
    private static func syncPointer() {
        guard let real = CGEvent(source: nil)?.location else { return }
        if abs(real.x - pointer.x) > 2 || abs(real.y - pointer.y) > 2 { pointer = real }
    }

    static func nudge(_ dx: Double, _ dy: Double) {
        syncPointer()
        var ids = [CGDirectDisplayID](repeating: 0, count: 16), n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        let screens = ids.prefix(Int(n)).map(CGDisplayBounds)
        var to = CGPoint(x: pointer.x + dx, y: pointer.y + dy)
        if !screens.contains(where: { $0.contains(to) }), let s = screens.first(where: { $0.contains(pointer) }) ?? screens.first {
            to = CGPoint(x: min(max(to.x, s.minX), s.maxX - 1), y: min(max(to.y, s.minY), s.maxY - 1))
        }
        let e = CGEvent(mouseEventSource: source, mouseType: held ? .leftMouseDragged : .mouseMoved, mouseCursorPosition: to, mouseButton: .left)
        e?.setDoubleValueField(.mouseEventDeltaX, value: to.x - pointer.x)
        e?.setDoubleValueField(.mouseEventDeltaY, value: to.y - pointer.y)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
        pointer = to
    }

    static func button(down: Bool) {
        syncPointer()
        if down {
            let again = Date().timeIntervalSince(lastClick.at) < 0.4 && hypot(pointer.x - lastClick.where.x, pointer.y - lastClick.where.y) < 6
            lastClick = (Date(), pointer, again ? lastClick.count + 1 : 1)
        }
        held = down
        let e = CGEvent(mouseEventSource: source, mouseType: down ? .leftMouseDown : .leftMouseUp, mouseCursorPosition: pointer, mouseButton: .left)
        e?.setIntegerValueField(.mouseEventClickState, value: Int64(lastClick.count))
        e?.flags = []
        e?.post(tap: .cghidEventTap)
    }

    static func rightClick() {
        syncPointer()
        for t in [CGEventType.rightMouseDown, .rightMouseUp] {
            let e = CGEvent(mouseEventSource: source, mouseType: t, mouseCursorPosition: pointer, mouseButton: .right)
            e?.flags = []
            e?.post(tap: .cghidEventTap)
        }
    }

    static func scrollPage(_ x: Int32, _ y: Int32) {
        let e = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2, wheel1: -y, wheel2: -x, wheel3: 0)
        e?.flags = []
        e?.post(tap: .cghidEventTap)
    }

    static func moveMouse(to p: CGPoint) {
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
    }
}
