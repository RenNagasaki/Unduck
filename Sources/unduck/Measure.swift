import CoreAudio
import DuckingCore
import Foundation

/// Diagnostics: plays a constant test tone on the default output and measures its level via Goertzel on
/// a device-stream tap of this process (or `--tap-pid`), plus the device's own input side if it has one
/// (Loopback passes through what was mixed into it). Prints the drop against the first two seconds.
enum Measure {
    struct Options {
        var toneHz = 12000.0
        var toneDb = -30.0
        var csvPath: String?
        var tapPid: pid_t?

        init?(_ args: ArraySlice<String>) {
            var it = args.makeIterator()
            while let a = it.next() {
                switch a {
                case "--freq": guard let v = it.next().flatMap(Double.init) else { return nil }; toneHz = v
                case "--db": guard let v = it.next().flatMap(Double.init) else { return nil }; toneDb = v
                case "--csv": guard let v = it.next() else { return nil }; csvPath = v
                case "--tap-pid": guard let v = it.next().flatMap(pid_t.init) else { return nil }; tapPid = v
                default: return nil
                }
            }
        }
    }

    static func run(_ o: Options) throws -> Never {
        let player = try TonePlayer(freq: o.toneHz, db: o.toneDb)
        let device = try OutputDevice.systemDefault()
        let pid = o.tapPid ?? getpid()
        guard let tapped = AudioProcesses.object(pid: pid) else { throw AudioError.pilot("no audio object for \(pid)") }
        let tap = try TapAggregate(CATapDescription(processes: [tapped], deviceUID: device.uid, stream: 0), device: device)
        let tapMeter = ToneMeter(sampleRate: tap.format.mSampleRate, freq: o.toneHz, blockSeconds: 0.1)
        let devMeter = tap.tapBuffer > 0 ? ToneMeter(sampleRate: tap.format.mSampleRate, freq: o.toneHz, blockSeconds: 0.1) : nil
        let tapBuffer = tap.tapBuffer
        try tap.start { input, _, _ in
            if let ch = ChannelView.channels(of: input, buffers: tapBuffer..<(tapBuffer + 1)).first { tapMeter.feed(ch, frames: ch.frames) }
            if let devMeter, let ch = ChannelView.channels(of: input, buffers: 0..<1).first { devMeter.feed(ch, frames: ch.frames) }
        }
        let signals = onTerminate { tap.destroy(); player.engine.stop() }

        var csv: FileHandle?
        if let p = o.csvPath {
            FileManager.default.createFile(atPath: p, contents: Data("t_s,tap_tone_db,tap_rms_db,dev_tone_db,dev_rms_db\n".utf8))
            csv = FileHandle(forWritingAtPath: p)
            csv?.seekToEndOfFile()
        }
        print(L10n.format(.measureHeader, "\(Int(o.toneHz))", "\(o.toneDb)", device.name, "\(pid)",
                          "\(Int(tap.format.mSampleRate))", L10n.text(devMeter == nil ? .valueNo : .valueYes)))
        print(L10n.text(.measureColumns))

        let start = Date()
        var reference: Double?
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
            csv?.write(Data(String(format: "%.2f,%.2f,%.2f,%.2f,%.2f\n", t, probe, dB(tapLevel.rms),
                                   dB(devLevel.amp), dB(devLevel.rms)).utf8))
        }
        timer.resume()
        withExtendedLifetime(signals) { dispatchMain() }
    }
}
