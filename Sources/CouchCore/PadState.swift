/// One snapshot of the controller. Sticks are -1...1, right and down positive.
public struct PadState: Equatable {
    public struct Buttons: OptionSet, Hashable {
        public let rawValue: UInt32
        public init(rawValue: UInt32) { self.rawValue = rawValue }
        public static let square = Buttons(rawValue: 1 << 4)
        public static let cross = Buttons(rawValue: 1 << 5)
        public static let circle = Buttons(rawValue: 1 << 6)
        public static let triangle = Buttons(rawValue: 1 << 7)
        public static let l1 = Buttons(rawValue: 1 << 8)
        public static let r1 = Buttons(rawValue: 1 << 9)
        public static let l2 = Buttons(rawValue: 1 << 10)
        public static let r2 = Buttons(rawValue: 1 << 11)
        public static let create = Buttons(rawValue: 1 << 12)
        public static let options = Buttons(rawValue: 1 << 13)
        public static let l3 = Buttons(rawValue: 1 << 14)
        public static let r3 = Buttons(rawValue: 1 << 15)
        public static let ps = Buttons(rawValue: 1 << 16)
        public static let touchpad = Buttons(rawValue: 1 << 17)
        public static let up = Buttons(rawValue: 1 << 24)
        public static let right = Buttons(rawValue: 1 << 25)
        public static let down = Buttons(rawValue: 1 << 26)
        public static let left = Buttons(rawValue: 1 << 27)
    }

    public var lx = 0.0, ly = 0.0, rx = 0.0, ry = 0.0
    public var buttons: Buttons = []
    /// Percent, in steps of 10. Nil when the report does not carry it.
    public var battery: Int?
    public var charging = false
    public init() {}
}

public enum PadReport: Equatable {
    case state(PadState)
    /// A 71-byte Opus frame from the controller's microphone.
    case audio([UInt8])

    /// `bytes` includes the report ID. Returns nil for anything unrecognised.
    public static func parse(_ bytes: [UInt8]) -> PadReport? {
        guard let id = bytes.first else { return nil }
        switch (id, bytes.count) {
        case (0x31, 74...):
            // Audio shares the button report's ID. Reading it as buttons would type garbage.
            if bytes[1] & 0x02 != 0 { return .audio(Array(bytes[3..<74])) }
            return .state(state(bytes, sticks: 2, buttons: 9, power: 54))
        case (0x01, 64...):
            return .state(state(bytes, sticks: 1, buttons: 8, power: 53))
        case (0x01, 10...):
            return .state(state(bytes, sticks: 1, buttons: 5))
        default:
            return nil
        }
    }

    private static func state(_ b: [UInt8], sticks s: Int, buttons k: Int, power: Int? = nil) -> PadState {
        func axis(_ v: UInt8) -> Double { max(-1, (Double(v) - 128) / 127) }
        var p = PadState()
        p.lx = axis(b[s]); p.ly = axis(b[s + 1]); p.rx = axis(b[s + 2]); p.ry = axis(b[s + 3])
        var raw = UInt32(b[k] & 0xF0) | UInt32(b[k + 1]) << 8 | UInt32(b[k + 2] & 0x03) << 16
        let hat: [PadState.Buttons] = [.up, [.up, .right], .right, [.right, .down], .down, [.down, .left], .left, [.left, .up]]
        let h = Int(b[k] & 0x0F)
        if h < 8 { raw |= hat[h].rawValue }
        p.buttons = .init(rawValue: raw)
        if let power {
            // High nibble: 0 discharging, 1 charging, 2 full. Anything else is an error state.
            switch b[power] >> 4 {
            case 0, 1: p.battery = min(Int(b[power] & 0x0F) * 10 + 5, 100); p.charging = b[power] >> 4 == 1
            case 2: p.battery = 100; p.charging = true
            default: break
            }
        }
        return p
    }
}
