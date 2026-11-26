import AudioToolbox
import AVFoundation
import DuckingCore
import Foundation

/// Constant sine via AVAudioEngine, on a given device or the default output.
final class TonePlayer {
    let engine = AVAudioEngine()
    let sampleRate: Double

    init(freq: Double, db: Double, device: OutputDevice? = nil) throws {
        if let device {
            guard let unit = engine.outputNode.audioUnit else { throw AudioError.pilot("no output unit") }
            var id = device.id
            let st = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &id, UInt32(MemoryLayout<AudioDeviceID>.size))
            guard st == noErr else { throw AudioError.pilot("CurrentDevice \(st)") }
        }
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
        do { try engine.start() } catch { throw AudioError.pilot("\(error)") }
    }
}

enum Pilot {
    static let hz = 19000.0
    static let db = -80.0
    static let argument = "--pilot"

    /// Child mode: play the pilot on the device until the parent is gone.
    static func runChild(deviceUID: String) -> Never {
        let player: TonePlayer
        do { player = try TonePlayer(freq: hz, db: db, device: try OutputDevice(uid: deviceUID)) } catch {
            FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
            exit(1)
        }
        let parent = getppid()
        Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { _ in
            if getppid() != parent { player.engine.stop(); exit(0) }
        }
        RunLoop.main.run()
        exit(0)
    }
}
