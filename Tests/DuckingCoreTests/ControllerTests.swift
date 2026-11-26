import DuckingCore
import Foundation
import Testing

private final class FakeCompensator: Compensating {
    let status: DeviceStatus
    var failure: String?
    private(set) var stopped = false
    init(_ device: UInt32) { status = DeviceStatus(device: device, name: "dev\(device)") }
    func stop() { stopped = true }
}

private struct MakeError: LocalizedError {
    var errorDescription: String? { "tap refused" }
}

private final class Harness {
    var made: [FakeCompensator] = []
    var refuse: Set<UInt32> = []
    lazy var controller = SessionController(teardownAfter: 2, excluded: Selection.excludedBundles) { [unowned self] device in
        if refuse.contains(device) { throw MakeError() }
        let c = FakeCompensator(device)
        made.append(c)
        return c
    }

    static let call = AudioClient(bundleID: Selection.callBundle, runningOutput: true, devices: [1])
    static func music(_ devices: UInt32...) -> AudioClient {
        AudioClient(bundleID: "com.apple.Music", runningOutput: true, devices: devices)
    }

    func tick(_ clients: [AudioClient], at now: Double, enabled: Bool = true) {
        controller.tick(clients: clients, outputDevices: [1, 2, 3], now: now, enabled: enabled)
    }

    var running: [UInt32] { made.filter { !$0.stopped }.map(\.status.device).sorted() }
}

@Suite struct SessionControllerTests {
    @Test func nothingIsTappedOutsideACall() {
        let h = Harness()
        h.tick([Harness.music(2)], at: 0)
        #expect(h.made.isEmpty)
        #expect(h.controller.snapshot.session == false)
    }

    @Test func callCompensatesEveryDeviceWithMusicButNotTheCallDevice() {
        let h = Harness()
        h.tick([Harness.call, Harness.music(2, 3)], at: 0)
        #expect(h.running == [2, 3])
        #expect(h.controller.snapshot.devices.map(\.device) == [2, 3])
        #expect(h.controller.snapshot.callActive)
    }

    @Test func followsMusicToAnotherDeviceDuringTheCall() {
        let h = Harness()
        h.tick([Harness.call, Harness.music(2)], at: 0)
        h.tick([Harness.call, Harness.music(3)], at: 0.1)
        #expect(h.running == [3])
        #expect(h.made.count == 2)
    }

    @Test func keepsTapsThroughTheTeardownDelayThenStops() {
        let h = Harness()
        h.tick([Harness.call, Harness.music(2)], at: 0)
        h.tick([Harness.music(2)], at: 1)
        h.tick([Harness.music(2)], at: 2.9)
        #expect(h.running == [2])
        h.tick([Harness.music(2)], at: 3)
        #expect(h.running.isEmpty)
        #expect(h.controller.snapshot.devices.isEmpty)
        #expect(h.made.count == 1)
    }

    @Test func disablingStopsAtOnceAndPreventsNewTaps() {
        let h = Harness()
        h.tick([Harness.call, Harness.music(2)], at: 0)
        h.tick([Harness.call, Harness.music(2)], at: 0.1, enabled: false)
        #expect(h.running.isEmpty)
        h.tick([Harness.call, Harness.music(2)], at: 0.2, enabled: false)
        #expect(h.made.count == 1)
        #expect(h.controller.snapshot.enabled == false)
    }

    @Test func refusedDeviceIsReportedAndNotRetriedUntilTheNextCall() {
        let h = Harness()
        h.refuse = [2]
        h.tick([Harness.call, Harness.music(2, 3)], at: 0)
        h.tick([Harness.call, Harness.music(2, 3)], at: 0.1)
        #expect(h.running == [3])
        #expect(h.controller.snapshot.errors == ["tap refused"])
        h.refuse = []
        h.tick([], at: 1)
        h.tick([], at: 3)
        h.tick([Harness.call, Harness.music(2, 3)], at: 4)
        #expect(h.running == [2, 3])
        #expect(h.controller.snapshot.errors.isEmpty)
    }

    @Test func failingCompensatorIsTornDownAndNotRecreated() {
        let h = Harness()
        h.tick([Harness.call, Harness.music(2)], at: 0)
        h.made[0].failure = "layout"
        h.tick([Harness.call, Harness.music(2)], at: 0.1)
        h.tick([Harness.call, Harness.music(2)], at: 0.2)
        #expect(h.made[0].stopped)
        #expect(h.made.count == 1)
        #expect(h.controller.snapshot.errors == ["dev2: layout"])
    }
}
