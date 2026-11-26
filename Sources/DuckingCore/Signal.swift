import CoreAudio
import os

/// Goertzel level of one frequency over fixed blocks; `onBlock(amplitude, rms)` runs once per block.
public final class ToneMeter: @unchecked Sendable {
    private let coeff: Double
    private let blockSize: Int
    private var s1 = 0.0, s2 = 0.0, n = 0, sumSq = 0.0
    private let onBlock: (Double, Double) -> Void
    private let lock = OSAllocatedUnfairLock(initialState: (amp: 0.0, rms: 0.0))

    public init(sampleRate: Double, freq: Double, blockSeconds: Double,
                onBlock: @escaping (Double, Double) -> Void = { _, _ in }) {
        blockSize = max(Int(sampleRate * blockSeconds), 1)
        let k = (Double(blockSize) * freq / sampleRate).rounded()
        coeff = 2 * cos(2 * .pi * k / Double(blockSize))
        self.onBlock = onBlock
    }

    public func feed(_ ch: ChannelView, frames: Int) {
        for i in 0..<frames {
            let x = Double(ch.base[i * ch.stride])
            let s0 = x + coeff * s1 - s2
            s2 = s1; s1 = s0
            sumSq += x * x
            n += 1
            if n == blockSize { finishBlock() }
        }
    }

    private func finishBlock() {
        let power = s1 * s1 + s2 * s2 - coeff * s1 * s2
        let amp = 2 * sqrt(max(power, 0)) / Double(blockSize)
        let rms = sqrt(sumSq / Double(blockSize))
        lock.withLock { $0 = (amp, rms) }
        onBlock(amp, rms)
        s1 = 0; s2 = 0; n = 0; sumSq = 0
    }

    public var latest: (amp: Double, rms: Double) { lock.withLock { $0 } }
}

/// One channel inside an AudioBufferList: interleaved channels share a buffer with stride = channel count.
public struct ChannelView {
    public let base: UnsafeMutablePointer<Float>
    public let stride: Int
    public let frames: Int

    public init(base: UnsafeMutablePointer<Float>, stride: Int, frames: Int) {
        self.base = base
        self.stride = stride
        self.frames = frames
    }

    /// All channels of the buffers in `range`, in order.
    public static func channels(of list: UnsafeMutableAudioBufferListPointer, buffers range: Range<Int>) -> [ChannelView] {
        var out: [ChannelView] = []
        for b in range where b < list.count {
            guard let data = list[b].mData else { continue }
            let n = Int(max(list[b].mNumberChannels, 1))
            let frames = Int(list[b].mDataByteSize) / MemoryLayout<Float>.size / n
            let p = data.assumingMemoryBound(to: Float.self)
            for c in 0..<n { out.append(ChannelView(base: p + c, stride: n, frames: frames)) }
        }
        return out
    }
}

public enum Replay {
    public struct Result: Equatable { public var limited = 0; public var peakIn = 0.0 }

    /// Writes `source` into `dest` channel by channel with one gain per frame from `ramp`, clamped to
    /// ±`ceiling`. Output channels without a source, and every frame when `enabled` is false, get silence.
    public static func render(source: [ChannelView], dest: [ChannelView], ramp: inout GainRamp,
                              ceiling: Float, enabled: Bool) -> Result {
        var result = Result()
        let frames = dest.map(\.frames).max() ?? 0
        for f in 0..<frames {
            let gain = Float(ramp.next())
            for (i, d) in dest.enumerated() where f < d.frames {
                guard i < source.count, f < source[i].frames else { d.base[f * d.stride] = 0; continue }
                let x = source[i].base[f * source[i].stride]
                result.peakIn = max(result.peakIn, Double(abs(x)))
                guard enabled else { d.base[f * d.stride] = 0; continue }
                var y = x * gain
                if abs(y) > ceiling { y = y > 0 ? ceiling : -ceiling; result.limited += 1 }
                d.base[f * d.stride] = y
            }
        }
        return result
    }
}
