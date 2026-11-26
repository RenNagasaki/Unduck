import CoreAudio
import DuckingCore
import Foundation
import os

/// Compensation of one output device:
/// - a pilot child (same binary) plays 19 kHz @ −80 dBFS on the device; a device-stream tap on that child
///   measures the current ducking gain g every 10 ms (the child is ducked like every other app),
/// - a muting tap on all other apps of the device (minus the call and ourselves) is replayed with 1/g.
/// Gain falls back to unity without call, with a missing/stale/unstable pilot; output limited to 1/g.
final class DeviceCompensator: Compensating, @unchecked Sendable {
    struct Settings {
        var maxGainDb = 80.0
        var riseDbPerSecond = 40.0
        var exponent = 1.0
        var staleAfter = 0.04
        var holdOff = 0.3
        var pilotGap = 0.05
    }

    private struct Live { var g = 1.0; var gain = 1.0; var limited = 0 }

    let device: OutputDevice
    private let child: Process
    private var pilotTap: TapAggregate?
    private var musicTap: TapAggregate?
    private let live = OSAllocatedUnfairLock(initialState: Live())

    init(deviceID: AudioDeviceID, call: CallFlag, excludedBundles: Set<String>, settings: Settings = Settings()) throws {
        guard let device = OutputDevice(id: deviceID) else { throw AudioError.deviceNotFound("\(deviceID)") }
        self.device = device
        child = Process()
        child.executableURL = URL(fileURLWithPath: Bundle.main.executablePath ?? CommandLine.arguments[0])
        child.arguments = [Pilot.argument, device.uid]
        do { try child.run() } catch { throw AudioError.pilot("\(error)") }
        do { try setUp(call: call, excludedBundles: excludedBundles, settings: settings) } catch {
            stop()
            throw error
        }
    }

    private func setUp(call: CallFlag, excludedBundles: Set<String>, settings: Settings) throws {
        guard let pilotObject = AudioProcesses.object(pid: child.processIdentifier) else {
            throw AudioError.pilot("no audio object")
        }

        let tracker = DuckTracker(reference: linear(Pilot.db), gapTicks: hostTicks(settings.pilotGap))
        // Device-stream taps measure exactly; a stereo-mixdown tap reads about 9 dB low.
        let pilot = try TapAggregate(CATapDescription(processes: [pilotObject], deviceUID: device.uid, stream: 0), device: device)
        pilotTap = pilot
        var pilotHost: UInt64 = 0
        let meter = ToneMeter(sampleRate: pilot.format.mSampleRate, freq: Pilot.hz, blockSeconds: 0.01) { amp, _ in
            tracker.pilotBlock(amplitude: amp, hostTime: pilotHost)
        }
        let pilotBuffer = pilot.tapBuffer
        try pilot.start { input, _, host in
            pilotHost = host
            if let ch = ChannelView.channels(of: input, buffers: pilotBuffer..<(pilotBuffer + 1)).first {
                meter.feed(ch, frames: ch.frames)
            }
        }

        // Our own audio object exists once the pilot tap does I/O; the bundle ID excludes us regardless.
        let own = [AudioProcesses.object(pid: getpid(), waitSeconds: 1), pilotObject].compactMap { $0 }
        let desc = CATapDescription(excludingProcesses: own, deviceUID: device.uid, stream: 0)
        desc.bundleIDs = Array(excludedBundles)
        desc.muteBehavior = .muted
        let music = try TapAggregate(desc, device: device)
        musicTap = music
        let policy = GainPolicy(maxGainDb: settings.maxGainDb, exponent: settings.exponent,
                                staleAfter: hostTicks(settings.staleAfter), holdOff: hostTicks(settings.holdOff))
        var ramp = GainRamp(riseDbPerSecond: settings.riseDbPerSecond, sampleRate: music.format.mSampleRate)
        let musicBuffer = music.tapBuffer
        let live = self.live
        try music.start { input, output, host in
            let s = tracker.state
            let t = policy.target(s, callActive: call.isActive, now: host)
            ramp.setTarget(t.gain)
            let source = ChannelView.channels(of: input, buffers: musicBuffer..<input.count)
            let dest = ChannelView.channels(of: output, buffers: 0..<output.count)
            let r = Replay.render(source: source, dest: dest, ramp: &ramp, ceiling: t.ceiling, enabled: true)
            let gain = ramp.current
            live.withLock { $0.g = s.g; $0.gain = gain; $0.limited += r.limited }
        }
    }

    var status: DeviceStatus {
        let l = live.withLock { l -> Live in let copy = l; l.limited = 0; return copy }
        return DeviceStatus(device: device.id, name: device.name, duckingDb: dB(l.g), gainDb: dB(l.gain), limited: l.limited)
    }

    var failure: String? {
        if musicTap?.isLayoutBroken == true || pilotTap?.isLayoutBroken == true { return L10n.text(.errorLayout) }
        if !child.isRunning { return L10n.text(.errorPilotExited) }
        return nil
    }

    func stop() {
        musicTap?.destroy()
        pilotTap?.destroy()
        musicTap = nil
        pilotTap = nil
        if child.isRunning { child.terminate() }
    }
}
