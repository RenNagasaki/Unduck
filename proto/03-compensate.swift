// Experiment 2b: compensate FaceTime ducking.
// - A child process (same binary, --pilot) plays a quiet 19 kHz pilot tone; a tap on that child measures
//   the current ducking gain g (the child is ducked like every other app).
// - A tap on the output device takes every process except FaceTime/avconferenced/callservicesd and
//   ourselves, mutes them at the source and replays the mix here. Measured: a muting tap delivers the
//   sources before ducking, only our replay is ducked, so the replay gain is 1/g (--exponent 2 for 1/g²).
// - Safety: gain drops instantly, rises slowly, falls back to 1 as soon as the pilot is missing or stale
//   (FaceTime restarts the I/O for 0.2 s right before it releases the ducking), and the output is
//   limited so that after ducking it can never exceed 0 dBFS.
import CoreAudio
import Foundation
import os

setvbuf(stdout, nil, _IOLBF, 0)

let pilotHz = 19000.0
let pilotDb = -80.0

if CommandLine.arguments.contains("--pilot") {
    let player = TonePlayer(freq: pilotHz, db: pilotDb)
    let parent = getppid()
    Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
        if getppid() != parent { player.engine.stop(); exit(0) }
    }
    RunLoop.main.run()
}

var maxGainDb = 80.0
var riseDbPerSecond = 40.0
var replay = true
var exponent = 1.0
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    switch a {
    case "--max-db": maxGainDb = Double(args.next() ?? "") ?? maxGainDb
    case "--rise": riseDbPerSecond = Double(args.next() ?? "") ?? riseDbPerSecond
    case "--no-replay": replay = false
    case "--exponent": exponent = Double(args.next() ?? "") ?? exponent
    default:
        FileHandle.standardError.write("usage: 03-compensate [--max-db dB] [--rise dB/s] [--exponent n] [--no-replay]\n".data(using: .utf8)!)
        exit(2)
    }
}

/// Shared between the pilot I/O thread (writes g) and the replay I/O thread (reads it).
final class DuckTracker {
    struct State { var g = 1.0; var lastValid: UInt64 = 0; var stableSince: UInt64 = 0; var callActive = false }
    private let lock = OSAllocatedUnfairLock(initialState: State())
    private let reference = linear(pilotDb)

    func pilotBlock(amplitude: Double, hostTime: UInt64) {
        let g = amplitude / reference
        lock.withLock { s in
            if g > linear(-90) && g < linear(3) {
                if s.lastValid == 0 || hostTime - s.lastValid > hostTicks(0.05) { s.stableSince = hostTime }
                s.g = min(g, 1)
                s.lastValid = hostTime
            } else {
                s.lastValid = 0
            }
        }
    }

    func setCallActive(_ active: Bool) { lock.withLock { $0.callActive = active } }

    var state: State { lock.withLock { $0 } }
}

func hostTicks(_ seconds: Double) -> UInt64 {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    return UInt64(seconds * 1e9 * Double(tb.denom) / Double(tb.numer))
}

let tracker = DuckTracker()
let staleAfter = hostTicks(0.04)
let holdOff = hostTicks(0.3)

// 1. Pilot child + tap on it.
let me = Bundle.main.executablePath ?? CommandLine.arguments[0]
let child = Process()
child.executableURL = URL(fileURLWithPath: me)
child.arguments = ["--pilot"]
do { try child.run() } catch { fail("Pilot-Prozess starten \(error)", -1) }

let device = OutputDevice.systemDefault()
// Device-stream taps measure exactly; the stereo-mixdown tap reads about 9 dB low.
let pilotTap = TapAggregate(CATapDescription(processes: [processObject(pid: child.processIdentifier)],
                                             deviceUID: device.uid, stream: 0), device: device)
var pilotHost: UInt64 = 0
let pilotMeter = ToneMeter(sampleRate: pilotTap.format.mSampleRate, freq: pilotHz, blockSeconds: 0.01) { amp, _ in
    tracker.pilotBlock(amplitude: amp, hostTime: pilotHost)
}
pilotTap.start { input, _, host in
    pilotHost = host
    pilotMeter.feed(input, buffer: pilotTap.tapBuffer)
}

// 2. Tap everything else on the output device, muted at the source, replayed with 1/g².
let ownBundle = Bundle.main.bundleIdentifier ?? "local.ducking.proto"
let excludedBundles = ["com.apple.FaceTime", "com.apple.avconferenced", "com.apple.TelephonyUtilities", ownBundle]
let desc = CATapDescription(excludingProcesses: [processObject(pid: getpid()), processObject(pid: child.processIdentifier)],
                            deviceUID: device.uid, stream: 0)
desc.bundleIDs = excludedBundles
desc.muteBehavior = replay ? .muted : .unmuted

var appliedGain = 1.0
var stats = OSAllocatedUnfairLock(initialState: (gain: 1.0, g: 1.0, limited: 0, peakIn: 0.0))
let musicTap = TapAggregate(desc, device: device)
let risePerSample = linear(riseDbPerSecond / musicTap.format.mSampleRate)
let maxGain = linear(maxGainDb)

musicTap.start { input, output, host in
    let s = tracker.state
    let valid = s.callActive && s.lastValid != 0 && host &- s.lastValid < staleAfter && host &- s.stableSince > holdOff
    let g = valid ? s.g : 1.0
    let target = min(pow(1 / g, exponent), maxGain)
    let ceiling = Float(1 / g)
    if target < appliedGain { appliedGain = target }

    let frames = frameCount(input, buffer: musicTap.tapBuffer)
    let tapChannels = Int(musicTap.format.mChannelsPerFrame)
    var limited = 0
    var peakIn = 0.0
    var outCh = 0
    for b in 0..<output.count {
        for c in 0..<Int(output[b].mNumberChannels) {
            defer { outCh += 1 }
            guard let (dst, dstStride) = channel(output, buffer: b, c) else { continue }
            let outFrames = min(frameCount(output, buffer: b), frames)
            var gain = appliedGain
            let src = outCh < tapChannels ? (musicTap.format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
                ? channel(input, buffer: musicTap.tapBuffer + outCh, 0)
                : channel(input, buffer: musicTap.tapBuffer, outCh)) : nil
            for f in 0..<frameCount(output, buffer: b) {
                if gain < target { gain = min(gain * risePerSample, target) }
                guard let (sp, ss) = src, f < outFrames else { dst[f * dstStride] = 0; continue }
                let x = sp[f * ss]
                guard replay else { dst[f * dstStride] = 0; peakIn = max(peakIn, Double(abs(x))); continue }
                peakIn = max(peakIn, Double(abs(x)))
                var y = x * Float(gain)
                if abs(y) > ceiling { y = y > 0 ? ceiling : -ceiling; limited += 1 }
                dst[f * dstStride] = y
            }
            if outCh == 0 || c == 0 { appliedGain = gain }
        }
    }
    let shownGain = appliedGain
    stats.withLock { $0 = (shownGain, g, $0.limited + limited, max($0.peakIn, peakIn)) }
}

// Independent of the pilot: compensate only while avconferenced is actually playing call audio.
let callPoll = DispatchSource.makeTimerSource(queue: .global(qos: .userInteractive))
callPoll.schedule(deadline: .now(), repeating: 0.02)
callPoll.setEventHandler {
    tracker.setCallActive(processObjects(bundleID: "com.apple.avconferenced").contains(where: isRunningOutput))
}
callPoll.resume()

let signals = onTerminate {
    musicTap.destroy()
    pilotTap.destroy()
    child.terminate()
}

print("Ausgabe: \(device.name); Pilot \(Int(pilotHz)) Hz @ \(pilotDb) dBFS; Wiedergabe: \(replay ? "an (Quellen stumm)" : "aus (nur messen)")")
print("max. Verstärkung \(maxGainDb) dB, Anstieg \(riseDbPerSecond) dB/s. Ctrl-C beendet, Ton kommt sofort zurück.")
let start = Date()
var lastLine = ""
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 0.5, repeating: 0.25)
timer.setEventHandler {
    let st = stats.withLock { s -> (gain: Double, g: Double, limited: Int, peakIn: Double) in
        let copy = s; s.limited = 0; s.peakIn = 0; return copy
    }
    let call = tracker.state.callActive ? "Anruf" : "kein Anruf"
    let line = String(format: "%@  Ducking %6.1f dB   Verstärkung %+6.1f dB   Eingang-Spitze %6.1f dBFS%@", call,
                      dB(st.g), dB(st.gain), dB(st.peakIn), st.limited > 0 ? "   begrenzt: \(st.limited)" : "")
    if line != lastLine || Int(Date().timeIntervalSince(start) * 4) % 20 == 0 {
        print(String(format: "%7.1fs  ", Date().timeIntervalSince(start)) + line)
        lastLine = line
    }
}
timer.resume()
dispatchMain()
