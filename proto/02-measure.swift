// Experiment 2a: measure FaceTime ducking.
// Plays a constant test tone to the default output and measures its level at two points:
//   tap    = Core Audio process tap on this process (or --tap-pid): sees the stream before or after ducking?
//   device = input side of the default output device (Loopback passes through what was mixed into it)
// Levels via Goertzel at the tone frequency, so speech and music barely disturb the reading.
import CoreAudio
import Foundation

setvbuf(stdout, nil, _IOLBF, 0)

var toneHz = 12000.0
var toneDb = -30.0
var csvPath: String? = nil
var tapPid: pid_t? = nil
var alsoPid: pid_t? = nil
var args = CommandLine.arguments.dropFirst().makeIterator()
while let a = args.next() {
    switch a {
    case "--freq": toneHz = Double(args.next() ?? "") ?? toneHz
    case "--db": toneDb = Double(args.next() ?? "") ?? toneDb
    case "--csv": csvPath = args.next()
    case "--tap-pid": tapPid = pid_t(args.next() ?? "")
    case "--also-pid": alsoPid = pid_t(args.next() ?? "")
    default:
        FileHandle.standardError.write("usage: 02-measure [--freq Hz] [--db dBFS] [--csv datei] [--tap-pid pid] [--also-pid pid]\n".data(using: .utf8)!)
        exit(2)
    }
}

let player = TonePlayer(freq: toneHz, db: toneDb)
let device = OutputDevice.systemDefault()
let tapped = processObject(pid: tapPid ?? getpid())
let tap = TapAggregate(CATapDescription(processes: [tapped], deviceUID: device.uid, stream: 0), device: device)
let tapMeter = ToneMeter(sampleRate: tap.format.mSampleRate, freq: toneHz, blockSeconds: 0.1)
let devMeter = tap.tapBuffer > 0 ? ToneMeter(sampleRate: tap.format.mSampleRate, freq: toneHz, blockSeconds: 0.1) : nil
tap.start { input, _, _ in
    tapMeter.feed(input, buffer: tap.tapBuffer)
    devMeter?.feed(input, buffer: 0)
}
let also = alsoPid.map { TapAggregate(CATapDescription(stereoMixdownOfProcesses: [processObject(pid: $0)]), device: device) }
let alsoMeter = also.map { ToneMeter(sampleRate: $0.format.mSampleRate, freq: toneHz, blockSeconds: 0.1) }
if let also, let alsoMeter { also.start { input, _, _ in alsoMeter.feed(input, buffer: also.tapBuffer) } }
let signals = onTerminate { tap.destroy(); also?.destroy(); player.engine.stop() }

var csv: FileHandle? = nil
if let p = csvPath {
    FileManager.default.createFile(atPath: p, contents: "t_s,tap_tone_db,tap_rms_db,dev_tone_db,dev_rms_db,also_tone_db\n".data(using: .utf8))
    csv = FileHandle(forWritingAtPath: p)
    csv?.seekToEndOfFile()
}

print("Ton \(Int(toneHz)) Hz @ \(toneDb) dBFS → \(device.name); Tap auf PID \(tapPid ?? getpid()) (\(Int(tap.format.mSampleRate)) Hz), Gerät-Eingang: \(devMeter == nil ? "keiner" : "ja")")
print("Zeit      Tap-Ton  Gerät-Ton  Δ(Tap)  Balken (Tap relativ zur Referenz, 1 # = 2 dB Absenkung)")

let start = Date()
var reference: Double? = nil
var referenceSamples: [Double] = []
let timer = DispatchSource.makeTimerSource(queue: .main)
timer.schedule(deadline: .now() + 0.5, repeating: 0.1)
timer.setEventHandler {
    let t = Date().timeIntervalSince(start)
    let tapLevel = tapMeter.latest
    let devLevel = devMeter?.latest ?? (amp: .nan, rms: .nan)
    let probe = dB(tapLevel.amp)
    if reference == nil {
        referenceSamples.append(probe)
        if referenceSamples.count == 20 { reference = referenceSamples.sorted()[10] }
    }
    let delta = reference.map { probe - $0 } ?? 0
    let bar = String(repeating: "#", count: max(0, min(30, Int(-delta / 2))))
    print(String(format: "%7.1fs  %6.1f   %7.1f   %+6.1f   %@", t, probe, dB(devLevel.amp), delta, bar))
    csv?.write(String(format: "%.2f,%.2f,%.2f,%.2f,%.2f,%.2f\n", t, probe, dB(tapLevel.rms), dB(devLevel.amp), dB(devLevel.rms), alsoMeter.map { dB($0.latest.amp) } ?? Double.nan).data(using: .utf8)!)
}
timer.resume()
dispatchMain()
