import Accelerate
import CoreAudio
import Foundation

/// Listens to the music player's sound through a Core Audio process tap (macOS asks the person once, for the app)
/// and keeps four bar heights for the island. Nothing is recorded: each block becomes four numbers and is dropped.
final class AudioMeter {
    private let queue = DispatchQueue(label: "velvane.audio-meter", qos: .userInteractive)
    private let lock = NSLock()
    private var tap = AudioObjectID(kAudioObjectUnknown)
    private var device = AudioObjectID(kAudioObjectUnknown)
    private var proc: AudioDeviceIOProcID?
    private var watch: DispatchWorkItem?
    // touched only on `queue` while running
    private var bands = AudioBands(sampleRate: 48000)
    private var rate: Double = 48000
    private var mono: [Float] = []
    // shared, under `lock`
    private var current: [Double]?
    private var heard = false
    private var lastBlock = Date.distantPast
    private var lastHeardStart = Date.distantPast
    private var samplesLogged = false
    private var staleCheck: Timer?
    /// Blocks stopped coming (the output device changed, the player restarted): the owner starts over.
    var onStale: (() -> Void)?

    private(set) var player: String?
    var running: Bool { proc != nil }

    /// The bars, or nil until something was heard (no permission yet, or nothing playing): the island then moves
    /// its bars by itself, as before.
    var levels: [Double]? {
        lock.lock(); defer { lock.unlock() }
        return heard && Date().timeIntervalSince(lastBlock) < 0.5 ? current : nil      // stale heights never freeze on screen
    }

    /// Starts listening to every sound process of the app with this bundle ID (and its helpers).
    @discardableResult
    func start(player bundleID: String) -> Bool {
        stop()
        let processes = Self.processes(matching: bundleID)
        guard !processes.isEmpty else { return false }
        let desc = CATapDescription(stereoMixdownOfProcesses: processes)
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        desc.name = "Velvane bars"
        var tapID = AudioObjectID(kAudioObjectUnknown)
        guard check(AudioHardwareCreateProcessTap(desc, &tapID), "create the tap") else { return false }
        tap = tapID
        guard let output = Self.defaultOutputUID() else { islandLog.notice("audio: no output device"); stop(); return false }
        let aggregate: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Velvane bars",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: output,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: output]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        guard check(AudioHardwareCreateAggregateDevice(aggregate as CFDictionary, &deviceID), "create the device") else { stop(); return false }
        device = deviceID
        rate = Self.sampleRate(of: tapID) ?? 48000
        bands = AudioBands(sampleRate: rate)
        lock.lock(); current = nil; heard = false; lastBlock = Date(); lock.unlock()
        var procID: AudioDeviceIOProcID?
        let made = AudioDeviceCreateIOProcIDWithBlock(&procID, deviceID, queue) { [weak self] _, input, _, _, _ in
            self?.consume(input)
        }
        guard check(made, "add the reader"), let procID else { stop(); return false }
        proc = procID
        guard check(AudioDeviceStart(deviceID, procID), "start") else { stop(); return false }
        player = bundleID
        islandLog.notice("audio: listening to \(processes.count, privacy: .public) sound process(es) of \(bundleID, privacy: .public) at \(Int(self.rate), privacy: .public) Hz")
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            guard let self, self.running else { return }
            self.lock.lock(); let age = Date().timeIntervalSince(self.lastBlock); self.lock.unlock()
            if age > 2 { self.onStale?() }
        }
        RunLoop.main.add(t, forMode: .common)
        staleCheck = t
        let w = DispatchWorkItem { [weak self] in
            guard let self, self.running, self.levels == nil else { return }
            islandLog.notice("audio: nothing heard after 4 s (no permission yet, or the player is silent); the bars move by themselves")
        }
        watch = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: w)
        return true
    }

    func stop() {
        watch?.cancel(); watch = nil
        staleCheck?.invalidate(); staleCheck = nil
        if let proc {
            AudioDeviceStop(device, proc)
            AudioDeviceDestroyIOProcID(device, proc)
        }
        proc = nil
        if device != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(device); device = kAudioObjectUnknown }
        if tap != kAudioObjectUnknown { AudioHardwareDestroyProcessTap(tap); tap = kAudioObjectUnknown }
        lock.lock(); current = nil; heard = false; samplesLogged = false; lock.unlock()
        player = nil
    }

    deinit { stop() }

    private func check(_ status: OSStatus, _ what: String) -> Bool {
        if status != noErr { islandLog.notice("audio: couldn't \(what, privacy: .public) (\(status, privacy: .public))") }
        return status == noErr
    }

    /// One block from the tap: mixed to mono, measured, dropped.
    private func consume(_ input: UnsafePointer<AudioBufferList>) {
        let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
        guard let first = list.first, first.mData != nil else { return }
        if list.count == 1 {                       // interleaved
            let ch = max(1, Int(first.mNumberChannels))
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size / ch
            let p = first.mData!.assumingMemoryBound(to: Float.self)
            if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
            for i in 0..<frames {
                var s: Float = 0
                for c in 0..<ch { s += p[i * ch + c] }
                mono[i] = s / Float(ch)
            }
        } else {                                   // one buffer per channel
            let frames = Int(first.mDataByteSize) / MemoryLayout<Float>.size
            if mono.count != frames { mono = [Float](repeating: 0, count: frames) }
            for i in 0..<frames { mono[i] = 0 }
            for b in list {
                guard let d = b.mData else { continue }
                let p = d.assumingMemoryBound(to: Float.self)
                for i in 0..<min(frames, Int(b.mDataByteSize) / MemoryLayout<Float>.size) { mono[i] += p[i] / Float(list.count) }
            }
        }
        guard !mono.isEmpty else { return }
        let dt = Double(mono.count) / rate
        let (silent, out) = mono.withUnsafeBufferPointer { (AudioBands.silent($0), bands.process($0, dt: dt)) }
        lock.lock()
        let firstSound = !heard && !silent
        if firstSound { heard = true; lastHeardStart = Date() }
        current = out.map(Double.init)
        lastBlock = Date()
        let sample = heard && !samplesLogged && Date().timeIntervalSince(lastHeardStart) > 2
        if sample { samplesLogged = true }
        lock.unlock()
        let ch = list.count == 1 ? Int(first.mNumberChannels) : list.count, frames = mono.count
        if firstSound {
            DispatchQueue.main.async { islandLog.notice("audio: hearing the music (\(ch, privacy: .public) channel(s), \(frames, privacy: .public) frames a block); the bars follow it") }
        }
        if sample {      // once, to see the heights really move within 0…1
            let text = out.map { String(format: "%.2f", $0) }.joined(separator: " ")
            DispatchQueue.main.async { islandLog.notice("audio: bar heights now \(text, privacy: .public)") }
        }
    }

    // MARK: Core Audio lookups

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }

    /// The sound processes whose bundle ID starts with this one (the app and its helpers).
    static func processes(matching prefix: String) -> [AudioObjectID] {
        var a = address(kAudioHardwarePropertyProcessObjectList)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &a, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.filter { (string(kAudioProcessPropertyBundleID, of: $0) ?? "").hasPrefix(prefix) }
    }

    private static func string(_ selector: AudioObjectPropertySelector, of id: AudioObjectID) -> String? {
        var a = address(selector)
        var value: CFString = "" as CFString
        var size = UInt32(MemoryLayout<CFString>.size)
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(id, &a, 0, nil, &size, $0) }
        return status == noErr ? value as String : nil
    }

    private static func defaultOutputUID() -> String? {
        var a = address(kAudioHardwarePropertyDefaultOutputDevice)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else { return nil }
        return string(kAudioDevicePropertyDeviceUID, of: id)
    }

    private static func sampleRate(of tap: AudioObjectID) -> Double? {
        var a = address(kAudioTapPropertyFormat)
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        guard AudioObjectGetPropertyData(tap, &a, 0, nil, &size, &format) == noErr, format.mSampleRate > 0 else { return nil }
        return format.mSampleRate
    }
}
