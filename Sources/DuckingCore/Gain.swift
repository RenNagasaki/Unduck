import Foundation
import os

public func dB(_ linear: Double) -> Double { 20 * log10(max(linear, 1e-12)) }
public func linear(_ db: Double) -> Double { pow(10, db / 20) }

/// Current ducking gain of one device, measured from the pilot tone. Written by the pilot I/O thread,
/// read by the replay I/O thread. Times are host ticks.
public final class DuckTracker: @unchecked Sendable {
    public struct State: Sendable, Equatable {
        public var g = 1.0
        public var lastValid: UInt64 = 0
        public var stableSince: UInt64 = 0

        public init(g: Double = 1, lastValid: UInt64 = 0, stableSince: UInt64 = 0) {
            self.g = g
            self.lastValid = lastValid
            self.stableSince = stableSince
        }
    }

    private let lock = OSAllocatedUnfairLock(initialState: State())
    private let reference: Double
    private let gapTicks: UInt64

    /// `reference`: pilot amplitude without ducking. A pause longer than `gapTicks` restarts the stability window.
    public init(reference: Double, gapTicks: UInt64) {
        self.reference = reference
        self.gapTicks = gapTicks
    }

    public func pilotBlock(amplitude: Double, hostTime: UInt64) {
        let g = amplitude / reference
        lock.withLock { s in
            // Below -90 dB the pilot is gone (I/O restart), above +3 dB something else is on the pilot bin.
            guard g > linear(-90), g < linear(3) else { s.lastValid = 0; return }
            if s.lastValid == 0 || hostTime &- s.lastValid > gapTicks { s.stableSince = hostTime }
            s.g = min(g, 1)
            s.lastValid = hostTime
        }
    }

    public var state: State { lock.withLock { $0 } }
}

/// Whether FaceTime call audio is running; written by the call poller, read by every replay thread.
public final class CallFlag: @unchecked Sendable {
    private let lock = OSAllocatedUnfairLock(initialState: false)
    public init() {}
    public var isActive: Bool {
        get { lock.withLock { $0 } }
        set { lock.withLock { $0 = newValue } }
    }
}

/// Turns the measured ducking into the replay gain. Our own replay is ducked by g, the muting tap
/// delivers the sources undocked, so the gain is (1/g)^exponent with exponent 1 (measured 2026-11-26).
public struct GainPolicy: Sendable {
    public var maxGain: Double
    public var exponent: Double
    public var staleAfter: UInt64
    public var holdOff: UInt64

    public init(maxGainDb: Double, exponent: Double, staleAfter: UInt64, holdOff: UInt64) {
        maxGain = linear(maxGainDb)
        self.exponent = exponent
        self.staleAfter = staleAfter
        self.holdOff = holdOff
    }

    /// Target gain and output ceiling (the level that lands at 0 dBFS after ducking).
    /// Falls back to unity whenever the call is over or the pilot is missing, stale or not yet stable.
    public func target(_ s: DuckTracker.State, callActive: Bool, now: UInt64) -> (gain: Double, ceiling: Float) {
        let trusted = callActive && s.lastValid != 0 && now &- s.lastValid < staleAfter && now &- s.stableSince >= holdOff
        guard trusted else { return (1, 1) }
        return (min(pow(1 / s.g, exponent), maxGain), Float(1 / s.g))
    }
}

/// Replay gain over time: drops to a lower target at once, rises towards a higher one at a fixed rate.
public struct GainRamp: Sendable {
    public private(set) var current = 1.0
    private let risePerSample: Double
    private var target = 1.0

    public init(riseDbPerSecond: Double, sampleRate: Double) {
        risePerSample = linear(riseDbPerSecond / sampleRate)
    }

    public mutating func setTarget(_ t: Double) {
        target = t
        if t < current { current = t }
    }

    public mutating func next() -> Double {
        if current < target { current = min(current * risePerSample, target) }
        return current
    }
}
