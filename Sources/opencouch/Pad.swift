import CouchCore
import Foundation
import IOKit.hid

/// Owns the DualSense over raw HID. GameController is not used because it misreads mic audio as buttons.
final class Pad {
    var onReport: ((PadReport) -> Void)?
    var onConnection: ((Bool) -> Void)?
    /// True while we hold the controller to ourselves so no other app sees it.
    private(set) var exclusive = false

    private let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    private var device: IOHIDDevice?
    private var isOpen = false
    private let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 1024)
    /// SetReport can block over Bluetooth, so writes never run on the reading thread.
    private let writes = DispatchQueue(label: "pad.writes")
    private var sequence: UInt8 = 0
    private var micTimer: DispatchSourceTimer?

    func start() {
        IOHIDManagerSetDeviceMatching(manager, [kIOHIDVendorIDKey: 0x054C, kIOHIDProductIDKey: 0x0CE6] as CFDictionary)
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(manager, { ctx, _, _, dev in
            Unmanaged<Pad>.fromOpaque(ctx!).takeUnretainedValue().attach(dev)
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(manager, { ctx, _, _, dev in
            Unmanaged<Pad>.fromOpaque(ctx!).takeUnretainedValue().detach(dev)
        }, me)
        IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    var connected: Bool { device != nil }
    var isBluetooth: Bool {
        device.flatMap { IOHIDDeviceGetProperty($0, kIOHIDTransportKey as CFString) as? String }?.contains("Bluetooth") ?? false
    }

    func setExclusive(_ want: Bool) {
        guard want != exclusive || !isOpen else { return }
        exclusive = want
        reopen()
    }

    private func attach(_ dev: IOHIDDevice) {
        guard device == nil else { return }
        device = dev
        reopen()
        log("controller connected, bluetooth=\(isBluetooth)")
        onConnection?(true)
    }

    private func detach(_ dev: IOHIDDevice) {
        guard device == dev else { return }
        setMic(false)
        device = nil; isOpen = false
        log("controller disconnected")
        onConnection?(false)
    }

    private func reopen() {
        guard let dev = device else { return }
        writes.sync {}
        if isOpen {
            IOHIDDeviceUnscheduleFromRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDDeviceClose(dev, 0)
        }
        let r = IOHIDDeviceOpen(dev, IOOptionBits(exclusive ? kIOHIDOptionsTypeSeizeDevice : kIOHIDOptionsTypeNone))
        isOpen = r == kIOReturnSuccess
        guard isOpen else { log(String(format: "controller open failed 0x%x (Input Monitoring permission?)", r)); return }
        // Reading this feature report switches Bluetooth from the short report to the full one.
        var feature = [UInt8](repeating: 0, count: 64); var n = feature.count
        IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0x05, &feature, &n)
        IOHIDDeviceRegisterInputReportCallback(dev, buffer, 1024, { ctx, _, _, _, _, bytes, count in
            guard let r = PadReport.parse(Array(UnsafeBufferPointer(start: bytes, count: count))) else { return }
            Unmanaged<Pad>.fromOpaque(ctx!).takeUnretainedValue().onReport?(r)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDDeviceScheduleWithRunLoop(dev, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
    }

    // MARK: Output

    private func send(_ make: @escaping (UInt8) -> [UInt8]) {
        guard let dev = device, isOpen, isBluetooth else { return }
        writes.async { [self] in
            var r = make(sequence)
            sequence = (sequence + 1) & 0x0F
            let crc = crc32([0xA2] + r.dropLast(4)), n = r.count
            for i in 0..<4 { r[n - 4 + i] = UInt8(truncatingIfNeeded: crc >> (8 * UInt32(i))) }
            let e = IOHIDDeviceSetReport(dev, kIOHIDReportTypeOutput, CFIndex(r[0]), r, r.count)
            if e != kIOReturnSuccess { log(String(format: "controller write failed 0x%x", e)) }
        }
    }

    func setLight(_ red: UInt8, _ green: UInt8, _ blue: UInt8) {
        send { seq in
            var r = [UInt8](repeating: 0, count: 78)
            r[0] = 0x31; r[1] = seq << 4; r[2] = 0x10
            r[4] = 0x04                       // only the light bar fields are valid
            r[47] = red; r[48] = green; r[49] = blue
            return r
        }
    }

    /// The controller needs a reminder twice a second to keep streaming its microphone.
    func setMic(_ on: Bool) {
        if on {
            guard micTimer == nil else { return }
            let t = DispatchSource.makeTimerSource(queue: .main)
            t.schedule(deadline: .now(), repeating: 0.5)
            t.setEventHandler { [weak self] in self?.sendMic(true) }
            t.resume()
            micTimer = t
        } else {
            guard let t = micTimer else { return }
            t.cancel(); micTimer = nil
            for _ in 0..<3 { sendMic(false) }
        }
    }

    private func sendMic(_ on: Bool) {
        send { seq in
            var r = [UInt8](repeating: 0, count: 142)
            r[0] = 0x32; r[1] = seq << 4; r[2] = 0x91; r[3] = 0x07; r[4] = on ? 0xFF : 0xFE
            for i in 5..<10 { r[i] = 64 }
            return r
        }
    }

    func flush() { writes.sync {} }
}

private func crc32(_ bytes: [UInt8]) -> UInt32 {
    var c: UInt32 = 0xFFFF_FFFF
    for b in bytes {
        c ^= UInt32(b)
        for _ in 0..<8 { c = (c >> 1) ^ (c & 1 != 0 ? 0xEDB8_8320 : 0) }
    }
    return ~c
}
