import DuckingCore
import Testing

private func near(_ a: Double, _ b: Double, _ tol: Double = 1e-9) -> Bool { abs(a - b) <= tol }

@Suite struct GainPolicyTests {
    let policy = GainPolicy(maxGainDb: 80, exponent: 1, staleAfter: 40, holdOff: 300)
    let ducked16 = DuckTracker.State(g: linear(-16), lastValid: 1000, stableSince: 500)

    @Test func compensatesTrustedPilotWithInverseGain() {
        let t = policy.target(ducked16, callActive: true, now: 1010)
        #expect(near(dB(t.gain), 16))
        #expect(near(dB(Double(t.ceiling)), 16, 1e-4))
    }

    @Test func unityWithoutCall() {
        let t = policy.target(ducked16, callActive: false, now: 1010)
        #expect(t.gain == 1 && t.ceiling == 1)
    }

    @Test func unityWithoutAnyPilotBlock() {
        var s = ducked16
        s.lastValid = 0
        #expect(policy.target(s, callActive: true, now: 1010).gain == 1)
    }

    @Test func unityOnceThePilotIsStale() {
        #expect(near(dB(policy.target(ducked16, callActive: true, now: 1039).gain), 16))
        let t = policy.target(ducked16, callActive: true, now: 1040)
        #expect(t.gain == 1 && t.ceiling == 1)
    }

    @Test func unityUntilThePilotIsStableForHoldOff() {
        var s = ducked16
        s.stableSince = 800
        #expect(policy.target(s, callActive: true, now: 1010).gain == 1)
        s.stableSince = 710
        #expect(near(dB(policy.target(s, callActive: true, now: 1010).gain), 16))
    }

    @Test func gainIsCappedButCeilingStillMatchesDucking() {
        let capped = GainPolicy(maxGainDb: 20, exponent: 1, staleAfter: 40, holdOff: 300)
        var s = ducked16
        s.g = linear(-30)
        let t = capped.target(s, callActive: true, now: 1010)
        #expect(near(dB(t.gain), 20))
        #expect(near(dB(Double(t.ceiling)), 30, 1e-4))
    }

    @Test func exponentScalesTheGainInDecibels() {
        let squared = GainPolicy(maxGainDb: 80, exponent: 2, staleAfter: 40, holdOff: 300)
        #expect(near(dB(squared.target(ducked16, callActive: true, now: 1010).gain), 32))
    }
}

@Suite struct DuckTrackerTests {
    let reference = linear(-80)

    @Test func measuresGainRelativeToReference() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: linear(-96), hostTime: 100)
        #expect(near(dB(t.state.g), -16))
        #expect(t.state == DuckTracker.State(g: t.state.g, lastValid: 100, stableSince: 100))
    }

    @Test func contiguousBlocksKeepTheStabilityWindow() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: reference, hostTime: 100)
        t.pilotBlock(amplitude: reference, hostTime: 150)
        t.pilotBlock(amplitude: reference, hostTime: 200)
        #expect(t.state.stableSince == 100)
    }

    @Test func gapLongerThanAllowedRestartsTheWindow() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: reference, hostTime: 100)
        t.pilotBlock(amplitude: reference, hostTime: 151)
        #expect(t.state.stableSince == 151)
    }

    @Test func missingPilotInvalidatesAndRestartsTheWindow() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: reference, hostTime: 100)
        t.pilotBlock(amplitude: linear(-171), hostTime: 110)
        #expect(t.state.lastValid == 0)
        t.pilotBlock(amplitude: reference, hostTime: 120)
        #expect(t.state.stableSince == 120)
    }

    @Test func foreignEnergyOnThePilotBinIsRejected() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: linear(-76), hostTime: 100)
        #expect(t.state.lastValid == 0)
    }

    @Test func slightlyLouderPilotCountsAsNoDucking() {
        let t = DuckTracker(reference: reference, gapTicks: 50)
        t.pilotBlock(amplitude: linear(-79), hostTime: 100)
        #expect(t.state.g == 1 && t.state.lastValid == 100)
    }
}

@Suite struct GainRampTests {
    @Test func dropsImmediately() {
        var r = GainRamp(riseDbPerSecond: 40, sampleRate: 100)
        r.setTarget(linear(20))
        for _ in 0..<50 { _ = r.next() }
        r.setTarget(0.5)
        #expect(r.current == 0.5)
        #expect(r.next() == 0.5)
    }

    @Test func risesAtTheConfiguredRate() {
        var r = GainRamp(riseDbPerSecond: 40, sampleRate: 100)
        r.setTarget(linear(80))
        for _ in 0..<50 { _ = r.next() }
        #expect(near(dB(r.current), 20, 1e-6))
        for _ in 0..<50 { _ = r.next() }
        #expect(near(dB(r.current), 40, 1e-6))
    }

    @Test func stopsExactlyAtTheTarget() {
        var r = GainRamp(riseDbPerSecond: 40, sampleRate: 100)
        r.setTarget(linear(1))
        for _ in 0..<100 { _ = r.next() }
        #expect(r.current == linear(1))
    }

    @Test func staysAtUnityWithoutTarget() {
        var r = GainRamp(riseDbPerSecond: 40, sampleRate: 100)
        #expect(r.next() == 1)
    }
}
