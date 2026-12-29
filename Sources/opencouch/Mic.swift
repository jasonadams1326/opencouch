import AudioToolbox
import COpus
import CoreAudio
import Foundation

/// Decodes the controller's Opus mic frames and plays them into BlackHole, which Wispr records from.
final class Mic {
    static let deviceUID = "BlackHole2ch_UID"
    private let queue = DispatchQueue(label: "mic")
    private var decoder: OpaquePointer?
    private var output: AudioQueueRef?
    private var pending: [Int16] = []
    private var started = false
    private(set) var frames = 0

    static var available: Bool { DefaultInput.device(uid: deviceUID) != nil }

    func start() {
        queue.async { [self] in
            guard output == nil else { return }
            frames = 0; pending = []; started = false
            var err: Int32 = 0
            decoder = opus_decoder_create(48000, 1, &err)
            var f = AudioStreamBasicDescription(mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
                mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
            var q: AudioQueueRef?
            guard err == 0, AudioQueueNewOutput(&f, { _, q, b in AudioQueueFreeBuffer(q, b) }, nil, nil, nil, 0, &q) == noErr, let q else {
                log("mic: cannot create audio output"); return
            }
            var uid = Mic.deviceUID as CFString
            let e = withUnsafePointer(to: &uid) { AudioQueueSetProperty(q, kAudioQueueProperty_CurrentDevice, $0, UInt32(MemoryLayout<CFString>.size)) }
            guard e == noErr else {
                // Never fall back to the default output: that would play the mic through the speakers.
                log("mic: BlackHole unavailable (\(e))"); AudioQueueDispose(q, true); return
            }
            output = q
        }
    }

    func feed(_ frame: [UInt8]) {
        queue.async { [self] in
            guard let output, let decoder else { return }
            var pcm = [Int16](repeating: 0, count: 960)
            let n = opus_decode(decoder, frame, Int32(frame.count), &pcm, 960, 0)
            guard n > 0 else { return }
            frames += 1
            for s in pcm.prefix(Int(n)) { pending.append(Int16(clamping: Int(s) * 4)) }
            // 60 ms head start hides Bluetooth jitter.
            guard started || pending.count >= 2880 else { return }
            var b: AudioQueueBufferRef?
            guard AudioQueueAllocateBuffer(output, UInt32(pending.count * 2), &b) == noErr, let b else { return }
            pending.withUnsafeBytes { b.pointee.mAudioData.copyMemory(from: $0.baseAddress!, byteCount: $0.count) }
            b.pointee.mAudioDataByteSize = UInt32(pending.count * 2)
            AudioQueueEnqueueBuffer(output, b, 0, nil)
            pending = []
            if !started { AudioQueueStart(output, nil); started = true }
        }
    }

    func stop() {
        queue.async { [self] in
            if let output { AudioQueueDispose(output, true) }
            if let decoder { opus_decoder_destroy(decoder) }
            if output != nil { log("mic: \(frames) frames") }
            output = nil; decoder = nil
        }
    }
}

/// Points the Mac's default input at the controller mic during dictation, then puts it back.
/// Wispr Flow follows it when its microphone is set to Auto-detect. Main thread only.
enum DefaultInput {
    private static let key = "inputToRestore"
    private static var pending: DispatchWorkItem?

    private static func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    static func device(uid: String) -> AudioObjectID? {
        var addr = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var uid = uid as CFString, id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        let e = withUnsafeMutablePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        return e == noErr && id != 0 ? id : nil
    }

    private static func currentUID() -> String? {
        var addr = address(kAudioHardwarePropertyDefaultInputDevice), id = AudioObjectID(0), size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &id) == noErr else { return nil }
        addr = address(kAudioDevicePropertyDeviceUID)
        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<CFString>.size)
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &uid) == noErr else { return nil }
        return uid?.takeRetainedValue() as String?
    }

    private static func set(uid: String) -> Bool {
        guard var id = device(uid: uid) else { return false }
        var addr = address(kAudioHardwarePropertyDefaultInputDevice)
        return AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, UInt32(MemoryLayout<AudioObjectID>.size), &id) == noErr
    }

    static func useController() {
        pending?.cancel()
        guard let now = currentUID(), now != Mic.deviceUID else { return }
        UserDefaults.standard.set(now, forKey: key)
        if !set(uid: Mic.deviceUID) { log("input: cannot switch to BlackHole") }
    }

    static func release(after seconds: Double) {
        pending?.cancel()
        let w = DispatchWorkItem { restore() }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    /// Also run at launch, in case a crash left BlackHole selected. Leaves a choice made by the user alone.
    static func restore() {
        guard let old = UserDefaults.standard.string(forKey: key) else { return }
        if currentUID() == Mic.deviceUID, !set(uid: old) {
            // The old mic is gone, for example AirPods back in their case.
            _ = set(uid: "BuiltInMicrophoneDevice")
        }
        UserDefaults.standard.removeObject(forKey: key)
    }
}

/// Game Mode doubles the Bluetooth rate for controllers. Without it over half the mic audio is lost.
enum GameMode {
    private static let tool = "/Applications/Xcode.app/Contents/Developer/usr/bin/gamepolicyctl"
    private static let queue = DispatchQueue(label: "gamemode")
    private static let key = "gameModeForced"
    private static var off: DispatchWorkItem?

    static func on() {
        off?.cancel()
        queue.async {
            guard !UserDefaults.standard.bool(forKey: key) else { return }
            UserDefaults.standard.set(true, forKey: key)
            run(tool, ["game-mode", "set", "on"])
        }
    }

    /// Stays on briefly so back-to-back dictations start at full quality.
    static func release(after seconds: Double) {
        off?.cancel()
        let w = DispatchWorkItem { restore() }
        off = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    /// Also run at launch, in case a crash left it on.
    static func restore() {
        queue.async {
            guard UserDefaults.standard.bool(forKey: key) else { return }
            if run(tool, ["game-mode", "set", "auto"]).ok { UserDefaults.standard.set(false, forKey: key) }
        }
    }

    static func flush() { queue.sync {} }
}
