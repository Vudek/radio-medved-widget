import Foundation
import Combine
import AVFoundation
import AudioToolbox
import MediaToolbox

// 10-полосный biquad-эквалайзер (32 Гц … 16 кГц, ±12 дБ) и MTAudioProcessingTap.
// Алгоритм и формат сохранённых настроек совпадают с iOS/Android-версиями,
// поэтому пресеты и ключи UserDefaults (rm_eq_*) общие для всех платформ.

let eqBands: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
let eqBandLabels = ["32", "64", "125", "250", "500", "1K", "2K", "4K", "8K", "16K"]
let eqMinDb: Float = -12
let eqMaxDb: Float = 12
let eqPreampMinDb: Float = -12
let eqPreampMaxDb: Float = 6

struct EqualizerSettings: Equatable {
    var enabled: Bool = false
    var gains: [Float] = Array(repeating: 0, count: eqBands.count)
    var preampDb: Float = 0
    var preset: String = "Flat"
}

struct EqualizerPreset: Identifiable, Equatable {
    let name: String
    let gains: [Float]
    let preampDb: Float
    var id: String { name }

    init(_ name: String, _ gains: [Float], _ preampDb: Float = 0) {
        self.name = name
        self.gains = gains
        self.preampDb = preampDb
    }
}

let eqPresets: [EqualizerPreset] = [
    EqualizerPreset("Flat", Array(repeating: 0, count: 10)),
    EqualizerPreset("Bass Boost", [7, 6, 4.5, 2, 0, 0, 0, 0, 0, 0], -2),
    EqualizerPreset("Club", [4, 3, 2, 0, 0, 2, 3, 4, 4, 3], -1),
    EqualizerPreset("Electronic", [5, 4, 1, 0, -1, 1, 2, 4, 5, 4], -1),
    EqualizerPreset("Pop", [-1, 1, 3, 4, 2, 0, -1, -1, 0, 1]),
    EqualizerPreset("Rock", [5, 4, 2, 0, -1, 1, 3, 4, 5, 4], -1),
    EqualizerPreset("Vocal", [-2, -1, 0, 2, 5, 5, 3, 1, 0, -1]),
    EqualizerPreset("Acoustic", [3, 2, 1, 1, 2, 2, 3, 3, 2, 2]),
    EqualizerPreset("Lo-fi", [2, 3, 4, 2, 0, -3, -4, -5, -6, -7]),
]

final class EqualizerStore: ObservableObject {
    @Published var settings: EqualizerSettings {
        didSet { save() }
    }

    private let defaults = UserDefaults.standard
    private static let gainsKey = "rm_eq_gains"
    private static let enabledKey = "rm_eq_enabled"
    private static let preampKey = "rm_eq_preamp"
    private static let presetKey = "rm_eq_preset"

    init() {
        let storage = UserDefaults.standard
        var loaded = EqualizerSettings()
        loaded.enabled = storage.bool(forKey: Self.enabledKey)
        if let raw = storage.string(forKey: Self.gainsKey) {
            let parsed = raw.split(separator: ",").compactMap { Float($0) }
            if parsed.count == eqBands.count {
                loaded.gains = parsed.map { min(max($0, eqMinDb), eqMaxDb) }
            }
        }
        loaded.preampDb = min(max(storage.float(forKey: Self.preampKey), eqPreampMinDb), eqPreampMaxDb)
        loaded.preset = storage.string(forKey: Self.presetKey) ?? "Flat"
        settings = loaded
    }

    private func save() {
        defaults.set(settings.enabled, forKey: Self.enabledKey)
        defaults.set(settings.gains.map { String(format: "%.2f", $0) }.joined(separator: ","), forKey: Self.gainsKey)
        defaults.set(settings.preampDb, forKey: Self.preampKey)
        defaults.set(settings.preset, forKey: Self.presetKey)
    }

    func setEnabled(_ enabled: Bool) {
        settings.enabled = enabled
    }

    func setBand(_ index: Int, value: Float) {
        guard settings.gains.indices.contains(index) else { return }
        var next = settings
        next.gains[index] = min(max(value, eqMinDb), eqMaxDb)
        next.preset = "Custom"
        settings = next
    }

    func setPreamp(_ value: Float) {
        let clamped = min(max(value, eqPreampMinDb), eqPreampMaxDb)
        guard abs(clamped - settings.preampDb) > 0.0001 else { return }
        var next = settings
        next.preampDb = clamped
        next.preset = "Custom"
        settings = next
    }

    func applyPreset(_ preset: EqualizerPreset) {
        var next = settings
        next.enabled = true
        next.gains = preset.gains
        next.preampDb = preset.preampDb
        next.preset = preset.name
        settings = next
    }

    func reset() {
        settings = EqualizerSettings()
    }

    /// Применить настройки, полученные по локальной сети (LAN Sync v1):
    /// значения зажимаются в допустимые диапазоны и сохраняются в UserDefaults,
    /// но не считаются локальным изменением пользователя.
    func applyRemote(_ remote: EqualizerSettings) {
        var next = remote
        guard next.gains.count == eqBands.count else { return }
        next.gains = next.gains.map { min(max($0, eqMinDb), eqMaxDb) }
        next.preampDb = min(max(next.preampDb, eqPreampMinDb), eqPreampMaxDb)
        if next != settings {
            settings = next
        }
    }
}

final class Biquad {
    var b0: Float = 1
    var b1: Float = 0
    var b2: Float = 0
    var a1: Float = 0
    var a2: Float = 0
    private var z1: Float = 0
    private var z2: Float = 0

    func setPeaking(sampleRate: Double, frequency: Float, gainDb: Float, q: Float = 1.41) {
        let a = pow(10.0, Double(gainDb) / 40.0)
        let w0 = 2.0 * Double.pi * Double(frequency) / sampleRate
        let alpha = sin(w0) / (2.0 * Double(q))
        let cosW0 = cos(w0)
        let a0 = 1.0 + alpha / a
        b0 = Float((1.0 + alpha * a) / a0)
        b1 = Float((-2.0 * cosW0) / a0)
        b2 = Float((1.0 - alpha * a) / a0)
        a1 = Float((-2.0 * cosW0) / a0)
        a2 = Float((1.0 - alpha / a) / a0)
        clear()
    }

    func setFlat() {
        b0 = 1
        b1 = 0
        b2 = 0
        a1 = 0
        a2 = 0
        clear()
    }

    func clear() {
        z1 = 0
        z2 = 0
    }

    func process(_ x: Float) -> Float {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

final class EqualizerDSP {
    private let lock = NSLock()
    private var settings = EqualizerSettings()
    private var revision: UInt64 = 0
    private var appliedRevision: UInt64 = .max
    private var sampleRate: Double = 48_000
    private var channels = 2
    private var isFloat = true
    private var isSigned16 = false
    private var interleaved = false
    private var filters: [[Biquad]] = []

    func update(_ newSettings: EqualizerSettings) {
        lock.lock()
        if newSettings != settings {
            settings = newSettings
            revision &+= 1
        }
        lock.unlock()
    }

    func prepare(format: AudioStreamBasicDescription) {
        lock.lock()
        defer { lock.unlock() }
        sampleRate = format.mSampleRate > 0 ? format.mSampleRate : 48_000
        channels = max(1, Int(format.mChannelsPerFrame))
        let flags = format.mFormatFlags
        isFloat = (flags & kAudioFormatFlagIsFloat) != 0
        isSigned16 = !isFloat && (flags & kAudioFormatFlagIsSignedInteger) != 0 && format.mBitsPerChannel == 16
        interleaved = (flags & kAudioFormatFlagIsNonInterleaved) == 0
        filters = (0..<channels).map { _ in
            (0..<eqBands.count).map { _ in Biquad() }
        }
        appliedRevision = .max
    }

    func unprepare() {
        lock.lock()
        filters = []
        appliedRevision = .max
        lock.unlock()
    }

    private func configureIfNeeded(settings current: EqualizerSettings, revision rev: UInt64) {
        if appliedRevision == rev { return }
        appliedRevision = rev
        if filters.count != channels {
            filters = (0..<channels).map { _ in (0..<eqBands.count).map { _ in Biquad() } }
        }
        for channel in 0..<channels {
            for band in 0..<eqBands.count {
                let gain = band < current.gains.count ? current.gains[band] : 0
                if !current.enabled || abs(gain) < 0.05 {
                    filters[channel][band].setFlat()
                } else {
                    filters[channel][band].setPeaking(
                        sampleRate: sampleRate,
                        frequency: eqBands[band],
                        gainDb: gain
                    )
                }
            }
        }
    }

    private func processSample(channel: Int, sample: Float, preamp: Float) -> Float {
        var value = sample
        for band in 0..<eqBands.count {
            value = filters[channel][band].process(value)
        }
        value *= preamp
        if value > 1 { value = 1 }
        if value < -1 { value = -1 }
        return value
    }

    func process(bufferList: UnsafeMutablePointer<AudioBufferList>) {
        lock.lock()
        let current = settings
        let rev = revision
        lock.unlock()
        configureIfNeeded(settings: current, revision: rev)
        if !current.enabled { return }
        let preamp = Float(pow(10.0, Double(current.preampDb) / 20.0))
        let buffers = UnsafeMutableAudioBufferListPointer(bufferList)
        if isFloat {
            let stride = MemoryLayout<Float>.stride
            if interleaved {
                guard let first = buffers.first, let data = first.mData else { return }
                let total = Int(first.mDataByteSize) / stride
                let ptr = data.bindMemory(to: Float.self, capacity: total)
                let frames = total / max(channels, 1)
                for frame in 0..<frames {
                    for channel in 0..<channels {
                        let index = frame * channels + channel
                        if index < total {
                            ptr[index] = processSample(channel: channel, sample: ptr[index], preamp: preamp)
                        }
                    }
                }
            } else {
                let count = min(channels, buffers.count)
                for channel in 0..<count {
                    guard let data = buffers[channel].mData else { continue }
                    let samples = Int(buffers[channel].mDataByteSize) / stride
                    let ptr = data.bindMemory(to: Float.self, capacity: samples)
                    for index in 0..<samples {
                        ptr[index] = processSample(channel: channel, sample: ptr[index], preamp: preamp)
                    }
                }
            }
        } else if isSigned16 {
            let stride = MemoryLayout<Int16>.stride
            if interleaved {
                guard let first = buffers.first, let data = first.mData else { return }
                let total = Int(first.mDataByteSize) / stride
                let ptr = data.bindMemory(to: Int16.self, capacity: total)
                let frames = total / max(channels, 1)
                for frame in 0..<frames {
                    for channel in 0..<channels {
                        let index = frame * channels + channel
                        if index < total {
                            var sample = Float(ptr[index]) / 32768.0
                            sample = processSample(channel: channel, sample: sample, preamp: preamp)
                            ptr[index] = Int16(max(-32768, min(32767, Int((sample * 32767.0).rounded()))))
                        }
                    }
                }
            } else {
                let count = min(channels, buffers.count)
                for channel in 0..<count {
                    guard let data = buffers[channel].mData else { continue }
                    let samples = Int(buffers[channel].mDataByteSize) / stride
                    let ptr = data.bindMemory(to: Int16.self, capacity: samples)
                    for index in 0..<samples {
                        var sample = Float(ptr[index]) / 32768.0
                        sample = processSample(channel: channel, sample: sample, preamp: preamp)
                        ptr[index] = Int16(max(-32768, min(32767, Int((sample * 32767.0).rounded()))))
                    }
                }
            }
        }
    }
}

enum EqualizerTapFactory {
    static func makeTap(dsp: EqualizerDSP) -> MTAudioProcessingTap? {
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: Unmanaged.passUnretained(dsp).toOpaque(),
            init: { _, clientInfo, tapStorageOut in
                tapStorageOut.pointee = clientInfo
            },
            finalize: { _ in },
            prepare: { tap, _, processingFormat in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<EqualizerDSP>.fromOpaque(storage).takeUnretainedValue()
                processor.prepare(format: processingFormat.pointee)
            },
            unprepare: { tap in
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<EqualizerDSP>.fromOpaque(storage).takeUnretainedValue()
                processor.unprepare()
            },
            process: { tap, numberFrames, _, bufferListInOut, numberFramesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(
                    tap,
                    numberFrames,
                    bufferListInOut,
                    flagsOut,
                    nil,
                    numberFramesOut
                )
                guard status == noErr else { return }
                let storage = MTAudioProcessingTapGetStorage(tap)
                let processor = Unmanaged<EqualizerDSP>.fromOpaque(storage).takeUnretainedValue()
                processor.process(bufferList: bufferListInOut)
            }
        )

        // Xcode 26 imported MTAudioProcessingTapCreate's out parameter with
        // CF_RETURNS_RETAINED; earlier SDKs expose it as Unmanaged.
        #if compiler(>=6.2)
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr else { return nil }
        return tap
        #else
        var tap: Unmanaged<MTAudioProcessingTap>?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault,
            &callbacks,
            kMTAudioProcessingTapCreationFlag_PostEffects,
            &tap
        )
        guard status == noErr else { return nil }
        return tap?.takeRetainedValue()
        #endif
    }
}
