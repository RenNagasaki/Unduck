import CoreAudio
import DuckingCore
import Foundation
import Testing

/// Owns sample memory for the duration of a test; ChannelView only borrows pointers.
private final class Buffer {
    let p: UnsafeMutablePointer<Float>
    let count: Int
    init(_ values: [Float]) {
        count = values.count
        p = .allocate(capacity: max(count, 1))
        p.initialize(from: values, count: count)
    }
    convenience init(repeating v: Float, count: Int) { self.init([Float](repeating: v, count: count)) }
    deinit { p.deallocate() }
    var values: [Float] { Array(UnsafeBufferPointer(start: p, count: count)) }
    func channel(_ c: Int, of n: Int) -> ChannelView { ChannelView(base: p + c, stride: n, frames: count / n) }
}

private func unityRamp() -> GainRamp { GainRamp(riseDbPerSecond: 40, sampleRate: 48000) }

private func sine(freq: Double, db: Double, frames: Int, rate: Double = 48000, phase: Double = 0) -> [Float] {
    let a = linear(db)
    return (0..<frames).map { Float(a * sin(2 * .pi * freq * Double($0) / rate + phase)) }
}

@Suite struct ChannelViewTests {
    @Test func splitsInterleavedAndNonInterleavedBuffersInOrder() {
        let device = Buffer(repeating: 7, count: 4)
        let interleaved = Buffer([1, 2, 3, 4, 5, 6])
        let mono = Buffer([9, 8, 7])
        let list = AudioBufferList.allocate(maximumBuffers: 3)
        defer { free(list.unsafeMutablePointer) }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 16, mData: device.p)
        list[1] = AudioBuffer(mNumberChannels: 2, mDataByteSize: 24, mData: interleaved.p)
        list[2] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 12, mData: mono.p)

        let ch = ChannelView.channels(of: list, buffers: 1..<3)

        #expect(ch.count == 3)
        #expect(ch.map(\.frames) == [3, 3, 3])
        #expect(ch.map { v in (0..<v.frames).map { v.base[$0 * v.stride] } } == [[1, 3, 5], [2, 4, 6], [9, 8, 7]])
    }

    @Test func rangeBeyondTheListIsIgnored() {
        let mono = Buffer([1, 2])
        let list = AudioBufferList.allocate(maximumBuffers: 1)
        defer { free(list.unsafeMutablePointer) }
        list[0] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 8, mData: mono.p)
        #expect(ChannelView.channels(of: list, buffers: 1..<4).isEmpty)
    }
}

@Suite struct ReplayTests {
    @Test func interleavedSourceKeepsLeftAndRightApart() {
        let src = Buffer([0.1, -0.2, 0.1, -0.2])
        let dst = Buffer(repeating: 9, count: 4)
        var ramp = unityRamp()
        ramp.setTarget(0.5)
        _ = Replay.render(source: [src.channel(0, of: 2), src.channel(1, of: 2)],
                          dest: [dst.channel(0, of: 2), dst.channel(1, of: 2)], ramp: &ramp, ceiling: 1, enabled: true)
        #expect(dst.values == [0.05, -0.1, 0.05, -0.1])
    }

    @Test func interleavedSourceIntoSeparateOutputBuffers() {
        let src = Buffer([0.1, -0.2, 0.3, -0.4])
        let left = Buffer(repeating: 9, count: 2), right = Buffer(repeating: 9, count: 2)
        var ramp = unityRamp()
        _ = Replay.render(source: [src.channel(0, of: 2), src.channel(1, of: 2)],
                          dest: [left.channel(0, of: 1), right.channel(0, of: 1)], ramp: &ramp, ceiling: 1, enabled: true)
        #expect(left.values == [0.1, 0.3])
        #expect(right.values == [-0.2, -0.4])
    }

    @Test func outputChannelsWithoutSourceAreSilent() {
        let src = Buffer([0.5, 0.5])
        let dst = Buffer(repeating: 9, count: 6)
        var ramp = unityRamp()
        _ = Replay.render(source: [src.channel(0, of: 1)],
                          dest: (0..<3).map { dst.channel($0, of: 3) }, ramp: &ramp, ceiling: 1, enabled: true)
        #expect(dst.values == [0.5, 0, 0, 0.5, 0, 0])
    }

    @Test func framesBeyondTheSourceAreSilent() {
        let src = Buffer([0.5, 0.5])
        let dst = Buffer(repeating: 9, count: 4)
        var ramp = unityRamp()
        _ = Replay.render(source: [src.channel(0, of: 1)], dest: [dst.channel(0, of: 1)],
                          ramp: &ramp, ceiling: 1, enabled: true)
        #expect(dst.values == [0.5, 0.5, 0, 0])
    }

    @Test func limiterClampsBothPolaritiesAndCounts() {
        let src = Buffer([0.4, -0.4, 0.1])
        let dst = Buffer(repeating: 9, count: 3)
        var ramp = unityRamp()
        ramp.setTarget(2)
        while ramp.current < 2 { _ = ramp.next() }
        let r = Replay.render(source: [src.channel(0, of: 1)], dest: [dst.channel(0, of: 1)],
                              ramp: &ramp, ceiling: 0.5, enabled: true)
        #expect(dst.values == [0.5, -0.5, 0.2])
        #expect(r.limited == 2)
        #expect(abs(r.peakIn - 0.4) < 1e-6)
    }

    @Test func disabledWritesSilenceButStillMeasuresTheInput() {
        let src = Buffer([0.3, -0.6])
        let dst = Buffer(repeating: 9, count: 2)
        var ramp = unityRamp()
        let r = Replay.render(source: [src.channel(0, of: 1)], dest: [dst.channel(0, of: 1)],
                              ramp: &ramp, ceiling: 1, enabled: false)
        #expect(dst.values == [0, 0])
        #expect(abs(r.peakIn - 0.6) < 1e-6)
        #expect(r.limited == 0)
    }

    @Test func gainRisesPerFrameAndIsSharedAcrossChannels() {
        let src = Buffer([Float](repeating: 0.01, count: 200))
        let dst = Buffer(repeating: 9, count: 200)
        var ramp = GainRamp(riseDbPerSecond: 40, sampleRate: 100)
        ramp.setTarget(linear(80))
        _ = Replay.render(source: [src.channel(0, of: 2), src.channel(1, of: 2)],
                          dest: [dst.channel(0, of: 2), dst.channel(1, of: 2)], ramp: &ramp, ceiling: 100, enabled: true)
        let v = dst.values
        #expect(v[0] == v[1] && v[198] == v[199])
        #expect(abs(dB(Double(v[198] / 0.01)) - 40) < 1e-3)
    }
}

@Suite struct ToneMeterTests {
    private func measure(_ samples: [Float], freq: Double, blockSeconds: Double, chunk: Int = 256) -> [(Double, Double)] {
        var blocks: [(Double, Double)] = []
        let meter = ToneMeter(sampleRate: 48000, freq: freq, blockSeconds: blockSeconds) { blocks.append(($0, $1)) }
        let buf = Buffer(samples)
        var i = 0
        while i < samples.count {
            let n = min(chunk, samples.count - i)
            meter.feed(ChannelView(base: buf.p + i, stride: 1, frames: n), frames: n)
            i += n
        }
        return blocks
    }

    @Test func pilotLevelIsExactAtMinus80() {
        let blocks = measure(sine(freq: 19000, db: -80, frames: 4800), freq: 19000, blockSeconds: 0.01)
        #expect(blocks.count == 10)
        for (amp, _) in blocks { #expect(abs(dB(amp) + 80) < 0.01) }
    }

    @Test func rmsOfASineIsAmplitudeOverRootTwo() {
        let blocks = measure(sine(freq: 1000, db: -20, frames: 4800), freq: 1000, blockSeconds: 0.1)
        #expect(blocks.count == 1)
        #expect(abs(dB(blocks[0].1) - (-20 - dB(2.squareRoot()))) < 0.01)
    }

    @Test func louderForeignToneDoesNotDisturbTheReading() {
        let tone = sine(freq: 12000, db: -30, frames: 4800)
        let foreign = sine(freq: 1234.5, db: -10, frames: 4800, phase: 0.7)
        let blocks = measure(zip(tone, foreign).map(+), freq: 12000, blockSeconds: 0.1)
        #expect(abs(dB(blocks[0].0) + 30) < 0.1)
    }

    @Test func foreignToneAloneReadsFarBelowTheTarget() {
        let blocks = measure(sine(freq: 1234.5, db: -10, frames: 4800), freq: 12000, blockSeconds: 0.1)
        #expect(dB(blocks[0].0) < -60)
    }

    @Test func readsOnlyTheGivenInterleavedChannel() {
        let l = sine(freq: 19000, db: -80, frames: 480), r = sine(freq: 19000, db: -40, frames: 480)
        let buf = Buffer(zip(l, r).flatMap { [$0, $1] })
        let meter = ToneMeter(sampleRate: 48000, freq: 19000, blockSeconds: 0.01)
        meter.feed(buf.channel(0, of: 2), frames: 480)
        #expect(abs(dB(meter.latest.amp) + 80) < 0.01)
    }

    @Test func partialBlockReportsNothing() {
        #expect(measure(sine(freq: 19000, db: -80, frames: 479), freq: 19000, blockSeconds: 0.01).isEmpty)
    }
}
