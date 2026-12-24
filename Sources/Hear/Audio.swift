import AVFoundation
import CoreAudio

/// When a sample was heard. The audio clock tells, because a busy Mac delivers buffers late and in bunches.
private func date(_ hostTime: UInt64) -> Date {
    let late = AVAudioTime.seconds(forHostTime: mach_absolute_time()) - AVAudioTime.seconds(forHostTime: hostTime)
    return Date() - (abs(late) < 2 ? late : 0)  // a device with a clock of its own invention
}

final class SystemAudio {
    private var tap = AudioObjectID(kAudioObjectUnknown), agg = AudioObjectID(kAudioObjectUnknown), io: AudioDeviceIOProcID?
    private let q = DispatchQueue(label: "tap", qos: .userInteractive)
    /// With the time of its first sample.
    var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)?
    private func check(_ s: OSStatus, _ what: String) throws { if s != noErr { throw NSError(domain: what, code: Int(s)) } }

    func start() throws {
        stop()
        let d = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        d.name = "Suflor"
        d.isPrivate = true
        d.muteBehavior = .unmuted
        try check(AudioHardwareCreateProcessTap(d, &tap), "tap")
        var fmt = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain
        )
        try check(AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &fmt), "format")
        guard let format = AVAudioFormat(streamDescription: &fmt) else { throw NSError(domain: "format", code: -1) }
        // Tap only, no sub-device: a USB headset's microphone can therefore never leak in.
        let desc: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Suflor", kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapUIDKey: d.uuid.uuidString, kAudioSubTapDriftCompensationKey: true]],
        ]
        try check(AudioHardwareCreateAggregateDevice(desc as CFDictionary, &agg), "aggregate")
        try check(
            AudioDeviceCreateIOProcIDWithBlock(&io, agg, q) { [weak self] _, inp, time, _, _ in
                guard let src = AVAudioPCMBuffer(pcmFormat: format, bufferListNoCopy: inp, deallocator: nil), src.frameLength > 0
                else { return }
                self?.onBuffer?(src, time.pointee.mFlags.contains(.hostTimeValid) ? date(time.pointee.mHostTime) : Date())
            }, "ioproc")
        try check(AudioDeviceStart(agg, io), "start")
        log("tap \(format.sampleRate) Hz \(format.channelCount) ch")
    }
    func stop() {
        if agg != kAudioObjectUnknown {
            if let io {
                AudioDeviceStop(agg, io)
                AudioDeviceDestroyIOProcID(agg, io)
            }
            AudioHardwareDestroyAggregateDevice(agg)
        }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap) }
        io = nil
        agg = AudioObjectID(kAudioObjectUnknown)
        tap = agg
    }
}

// MARK: - Microphone (only to follow the user's own reading)

final class Microphone {
    private var engine = AVAudioEngine(), watch: Any?
    var onBuffer: ((AVAudioPCMBuffer, Date) -> Void)?
    func start() throws {
        stop()
        engine = AVAudioEngine()
        let n = engine.inputNode
        let f = n.outputFormat(forBus: 0)
        guard f.sampleRate > 0 else { throw NSError(domain: tr("no microphone"), code: -1) }
        n.installTap(onBus: 0, bufferSize: 2048, format: f) { [weak self] b, time in
            self?.onBuffer?(b, time.isHostTimeValid ? date(time.hostTime) : Date())
        }
        try engine.start()
        watch = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) {
            [weak self] _ in
            self?.retry()
        }  // headset plugged in or removed
        on = true
        log("mic \(f.sampleRate) Hz")
    }
    private var on = false
    private func retry(_ wait: Double = 0.4) {
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self, self.on else { return }
            do { try self.start() } catch {
                log("mic retry: \(error)")
                self.on = true
                self.retry(1)
            }
        }
    }
    func stop() {
        on = false
        if let watch { NotificationCenter.default.removeObserver(watch) }
        watch = nil
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
}

// MARK: - Call guard

/// Who had the microphone when somebody was last seen using it.
private var callers = Set<pid_t>()
/// Whether one of them still plays sound. An app may let go of the microphone while he is muted, but its call goes on and is heard.
func callerStillPlays() -> Bool { processes(kAudioProcessPropertyIsRunningOutput)?.isDisjoint(with: callers) == false }

/// True when another app is using the microphone, which means a call may be open. The app must stay silent then.
func otherAppUsesMicrophone() -> Bool {
    guard let now = processes(kAudioProcessPropertyIsRunningInput) else { return true }  // cannot tell: stay silent
    if !now.isEmpty { callers = now }
    return !now.isEmpty
}
/// One value that Core Audio keeps about a device or a process.
private func read<T: BitwiseCopyable>(_ object: AudioObjectID, _ property: AudioObjectPropertySelector, _ value: T) -> T? {
    var address = AudioObjectPropertyAddress(
        mSelector: property, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var value = value
    var size = UInt32(MemoryLayout<T>.size)
    return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
}

/// The other apps for which this is so.
private func processes(_ property: AudioObjectPropertySelector) -> Set<pid_t>? {
    let sys = AudioObjectID(kAudioObjectSystemObject)
    var a = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyProcessObjectList, mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain)
    var n: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(sys, &a, 0, nil, &n) == noErr else { return nil }
    var ids = [AudioObjectID](repeating: 0, count: Int(n) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(sys, &a, 0, nil, &n, &ids) == noErr else { return nil }
    return Set(ids.filter { read($0, property, UInt32(0)) == 1 }.compactMap { read($0, kAudioProcessPropertyPID, pid_t(0)) }).subtracting([getpid()])
}

/// Changes when the headphones change, or when a call switches them to a lower sample rate.
func outputSignature() -> String {
    let device = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, AudioObjectID(0)) ?? 0
    return "\(device) \(read(device, kAudioDevicePropertyNominalSampleRate, 0.0) ?? 0)"
}

/// Sound that comes out of the Mac itself reaches the microphone again; from headphones it does not. In doubt it does.
func playsThroughSpeakers() -> Bool {
    func read(_ o: AudioObjectID, _ sel: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> UInt32? {
        var a = AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var v: UInt32 = 0
        var n = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(o, &a, 0, nil, &n, &v) == noErr ? v : nil
    }
    let system = AudioObjectID(kAudioObjectSystemObject), all = kAudioObjectPropertyScopeGlobal
    guard let device = read(system, kAudioHardwarePropertyDefaultOutputDevice, all),
        let kind = read(device, kAudioDevicePropertyTransportType, all)
    else { return true }
    switch kind {
    case kAudioDeviceTransportTypeBuiltIn:
        return read(device, kAudioDevicePropertyDataSource, kAudioObjectPropertyScopeOutput) != 0x6864_706E  // 'hdpn', the headphone socket
    // Later: a Bluetooth or USB loudspeaker counts as headphones; give him a switch if he ever uses one in a call
    case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB: return false
    default: return true
    }
}
