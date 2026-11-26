// Shared helpers for the ducking prototypes (built together with each tool via build.sh).
import AVFoundation
import CoreAudio
import Foundation
import os

func fail(_ what: String, _ st: OSStatus) -> Never {
    FileHandle.standardError.write("\(what) fehlgeschlagen: \(st)\n".data(using: .utf8)!)
    exit(1)
}

func address(_ sel: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func getProperty<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ initial: T,
                    scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T {
    var a = address(sel, scope)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    let st = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(obj, &a, 0, nil, &size, $0) }
    if st != noErr { fail("AudioObjectGetPropertyData(\(sel))", st) }
    return value
}

func getString(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String {
    getProperty(obj, sel, "" as CFString) as String
}

func dB(_ linear: Double) -> Double { 20 * log10(max(linear, 1e-12)) }
func linear(_ db: Double) -> Double { pow(10, db / 20) }

struct OutputDevice {
    let id: AudioDeviceID
    let name: String
    let uid: String
    var inputStreamCount: Int {
        var a = address(kAudioDevicePropertyStreams, kAudioObjectPropertyScopeInput)
        var size: UInt32 = 0
        AudioObjectGetPropertyDataSize(id, &a, 0, nil, &size)
        return Int(size) / MemoryLayout<AudioStreamID>.size
    }

    static func systemDefault() -> OutputDevice {
        let id: AudioDeviceID = getProperty(AudioObjectID(kAudioObjectSystemObject),
                                            kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0))
        return OutputDevice(id: id, name: getString(id, kAudioObjectPropertyName),
                            uid: getString(id, kAudioDevicePropertyDeviceUID))
    }
}

/// Audio object of a process; it only exists once the process does audio I/O, hence the wait.
func processObject(pid: pid_t, waitSeconds: Double = 3) -> AudioObjectID {
    let deadline = Date().addingTimeInterval(waitSeconds)
    var pidVar = pid
    repeat {
        var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
        var obj = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let st = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a,
                                            UInt32(MemoryLayout<pid_t>.size), &pidVar, &size, &obj)
        if st == noErr && obj != kAudioObjectUnknown { return obj }
        Thread.sleep(forTimeInterval: 0.05)
    } while Date() < deadline
    fail("Prozessobjekt für PID \(pid)", -1)
}

/// Channel `ch` of an AudioBufferList as (pointer, stride), for interleaved and non-interleaved layouts.
func channel(_ list: UnsafeMutableAudioBufferListPointer, buffer: Int, _ ch: Int) -> (UnsafeMutablePointer<Float>, Int)? {
    guard buffer < list.count, let data = list[buffer].mData else { return nil }
    let n = Int(max(list[buffer].mNumberChannels, 1))
    guard ch < n else { return nil }
    return (data.assumingMemoryBound(to: Float.self) + ch, n)
}

func frameCount(_ list: UnsafeMutableAudioBufferListPointer, buffer: Int) -> Int {
    guard buffer < list.count else { return 0 }
    let n = Int(max(list[buffer].mNumberChannels, 1))
    return Int(list[buffer].mDataByteSize) / MemoryLayout<Float>.size / n
}

/// Goertzel level of one frequency over fixed blocks; calls `onBlock(amplitude, rms)` per block.
final class ToneMeter {
    private let coeff: Double
    private let blockSize: Int
    private var s1 = 0.0, s2 = 0.0, n = 0, sumSq = 0.0
    private let onBlock: (Double, Double) -> Void
    private let lock = OSAllocatedUnfairLock(initialState: (amp: 0.0, rms: 0.0))

    init(sampleRate: Double, freq: Double, blockSeconds: Double, onBlock: @escaping (Double, Double) -> Void = { _, _ in }) {
        blockSize = Int(sampleRate * blockSeconds)
        let k = (Double(blockSize) * freq / sampleRate).rounded()
        coeff = 2 * cos(2 * .pi * k / Double(blockSize))
        self.onBlock = onBlock
    }

    func feed(_ samples: UnsafePointer<Float>, count: Int, stride: Int) {
        for i in 0..<count {
            let x = Double(samples[i * stride])
            let s0 = x + coeff * s1 - s2
            s2 = s1; s1 = s0
            sumSq += x * x
            n += 1
            if n == blockSize { finishBlock() }
        }
    }

    func feed(_ list: UnsafeMutableAudioBufferListPointer, buffer: Int) {
        guard let (p, stride) = channel(list, buffer: buffer, 0) else { return }
        feed(p, count: frameCount(list, buffer: buffer), stride: stride)
    }

    private func finishBlock() {
        let power = s1 * s1 + s2 * s2 - coeff * s1 * s2
        let amp = 2 * sqrt(max(power, 0)) / Double(blockSize)
        let rms = sqrt(sumSq / Double(blockSize))
        lock.withLock { $0 = (amp, rms) }
        onBlock(amp, rms)
        s1 = 0; s2 = 0; n = 0; sumSq = 0
    }

    var latest: (amp: Double, rms: Double) { lock.withLock { $0 } }
}

/// Constant sine on the default output via AVAudioEngine.
final class TonePlayer {
    let engine = AVAudioEngine()
    let sampleRate: Double

    init(freq: Double, db: Double) {
        sampleRate = engine.outputNode.inputFormat(forBus: 0).sampleRate
        let amplitude = Float(linear(db))
        let step = 2 * Double.pi * freq / sampleRate
        var phase = 0.0
        let source = AVAudioSourceNode { _, _, frames, abl -> OSStatus in
            let bufs = UnsafeMutableAudioBufferListPointer(abl)
            for f in 0..<Int(frames) {
                let v = amplitude * Float(sin(phase))
                phase += step
                if phase > 2 * .pi { phase -= 2 * .pi }
                for b in bufs { b.mData!.assumingMemoryBound(to: Float.self)[f] = v }
            }
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode,
                       format: AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2))
        do { try engine.start() } catch { fail("AVAudioEngine.start \(error)", -1) }
    }
}

/// Process tap inside a private aggregate device whose main sub-device is `device`.
/// Input buffers: the device's own input streams first, the tap stream last (`tapBuffer`).
/// The aggregate's output streams are the device's outputs, so the IOProc can also play.
final class TapAggregate {
    let tapID: AudioObjectID
    let aggregateID: AudioObjectID
    let format: AudioStreamBasicDescription
    let tapBuffer: Int
    private var procID: AudioDeviceIOProcID?

    init(_ desc: CATapDescription, device: OutputDevice) {
        desc.uuid = UUID()
        desc.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        var st = AudioHardwareCreateProcessTap(desc, &tap)
        if st != noErr { fail("AudioHardwareCreateProcessTap (Berechtigung Systemaudio-Aufnahme?)", st) }
        tapID = tap
        format = getProperty(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription())
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "ducking-proto",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: device.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: device.uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var aggID = AudioObjectID(kAudioObjectUnknown)
        st = AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID)
        if st != noErr { fail("AudioHardwareCreateAggregateDevice", st) }
        aggregateID = aggID
        tapBuffer = device.inputStreamCount
    }

    /// `io(input, output, hostTime)`; checks that the tap buffer sits where expected before the first callback.
    func start(_ io: @escaping (UnsafeMutableAudioBufferListPointer, UnsafeMutableAudioBufferListPointer, UInt64) -> Void) {
        let expected = tapBuffer + 1
        let tapChannels = Int(format.mChannelsPerFrame)
        let nonInterleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        var checked = false
        var st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { _, input, _, output, outTime in
            let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outList = UnsafeMutableAudioBufferListPointer(output)
            if !checked {
                let ok = inList.count == expected
                    && (nonInterleaved
                        || Int(inList[expected - 1].mNumberChannels) == tapChannels)
                if !ok {
                    FileHandle.standardError.write("Unerwartetes Puffer-Layout: \(inList.count) Eingangspuffer, erwartet \(expected) — Abbruch\n".data(using: .utf8)!)
                    exit(3)
                }
                checked = true
            }
            io(inList, outList, outTime.pointee.mHostTime)
        }
        if st != noErr { fail("AudioDeviceCreateIOProcID", st) }
        st = AudioDeviceStart(aggregateID, procID)
        if st != noErr { fail("AudioDeviceStart", st) }
    }

    func destroy() {
        if let p = procID { AudioDeviceStop(aggregateID, p); AudioDeviceDestroyIOProcID(aggregateID, p) }
        AudioHardwareDestroyAggregateDevice(aggregateID)
        AudioHardwareDestroyProcessTap(tapID)
    }
}

func onTerminate(_ cleanup: @escaping () -> Void) -> [DispatchSourceSignal] {
    [SIGINT, SIGTERM, SIGHUP].map { sig in
        signal(sig, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        src.setEventHandler { cleanup(); print("\nbeendet"); exit(0) }
        src.resume()
        return src
    }
}

/// Audio process objects whose bundle ID equals `bundleID`.
func processObjects(bundleID: String) -> [AudioObjectID] {
    var a = address(kAudioHardwarePropertyProcessObjectList)
    var size: UInt32 = 0
    AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size)
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &ids)
    return ids.filter { obj in
        var b = address(kAudioProcessPropertyBundleID)
        var value: Unmanaged<CFString>?
        var s = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(obj, &b, 0, nil, &s, &value) == noErr, let v = value else { return false }
        return (v.takeRetainedValue() as String) == bundleID
    }
}

func isRunningOutput(_ process: AudioObjectID) -> Bool {
    var a = address(kAudioProcessPropertyIsRunningOutput)
    var running: UInt32 = 0
    var size = UInt32(MemoryLayout<UInt32>.size)
    return AudioObjectGetPropertyData(process, &a, 0, nil, &size, &running) == noErr && running != 0
}
