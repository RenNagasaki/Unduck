import DuckingCore
import Testing

@Suite struct SelectionTests {
    let call = AudioClient(bundleID: Selection.callBundle, runningOutput: true, devices: [1])

    @Test func callIsActiveOnlyWhileAvconferencedPlays() {
        #expect(Selection.callActive([call]))
        #expect(!Selection.callActive([AudioClient(bundleID: Selection.callBundle, runningOutput: false, devices: [1])]))
        #expect(!Selection.callActive([AudioClient(bundleID: "com.apple.FaceTime", runningOutput: true, devices: [1])]))
        #expect(!Selection.callActive([]))
    }

    @Test func compensatesDevicesOfPlayingNonExcludedApps() {
        let clients = [
            call,
            AudioClient(bundleID: "com.apple.Music", runningOutput: true, devices: [2, 9]),
            AudioClient(bundleID: nil, runningOutput: true, devices: [3]),
            AudioClient(bundleID: "com.example.paused", runningOutput: false, devices: [4]),
            AudioClient(bundleID: "local.unduck", runningOutput: true, devices: [5]),
        ]
        let devices = Selection.devicesToCompensate(clients, excluded: Selection.excludedBundles.union(["local.unduck"]),
                                                    outputDevices: [1, 2, 3, 4, 5])
        #expect(devices == [2, 3])
    }

    @Test func sameDeviceFromSeveralAppsAppearsOnce() {
        let clients = [AudioClient(bundleID: "a", runningOutput: true, devices: [2]),
                       AudioClient(bundleID: "b", runningOutput: true, devices: [2])]
        #expect(Selection.devicesToCompensate(clients, excluded: [], outputDevices: [2]) == [2])
    }
}

@Suite struct SessionPolicyTests {
    @Test func startsOnceWhenTheCallBegins() {
        var p = SessionPolicy(teardownAfter: 2)
        #expect(p.update(callActive: false, now: 0) == .none)
        #expect(p.update(callActive: true, now: 1) == .start)
        #expect(p.update(callActive: true, now: 1.02) == .none)
        #expect(p.running)
    }

    @Test func stopsOnlyAfterTwoSecondsWithoutCallAudio() {
        var p = SessionPolicy(teardownAfter: 2)
        _ = p.update(callActive: true, now: 0)
        #expect(p.update(callActive: false, now: 10) == .none)
        #expect(p.update(callActive: false, now: 11.99) == .none)
        #expect(p.update(callActive: false, now: 12) == .stop)
        #expect(!p.running)
        #expect(p.update(callActive: false, now: 15) == .none)
    }

    @Test func shortDropoutDoesNotTearDownAndResetsTheTimer() {
        var p = SessionPolicy(teardownAfter: 2)
        _ = p.update(callActive: true, now: 0)
        _ = p.update(callActive: false, now: 1)
        #expect(p.update(callActive: true, now: 1.2) == .none)
        #expect(p.update(callActive: false, now: 2.5) == .none)
        #expect(p.update(callActive: false, now: 3.5) == .none)
        #expect(p.running)
        #expect(p.update(callActive: false, now: 4.5) == .stop)
    }

    @Test func nextCallStartsAgainAfterTeardown() {
        var p = SessionPolicy(teardownAfter: 2)
        _ = p.update(callActive: true, now: 0)
        _ = p.update(callActive: false, now: 1)
        _ = p.update(callActive: false, now: 3)
        #expect(p.update(callActive: true, now: 4) == .start)
    }
}
