import DuckingCore
import Foundation
import os

/// Runs the compensation: a 20 ms call poll that drives the replay fallback directly, and a slower
/// session loop that creates and removes the per-device compensators. Separate queues, because
/// creating a compensator blocks (pilot start) and must never delay the unity fallback after hang-up.
final class Engine: @unchecked Sendable {
    let call = CallFlag()
    private let controller: SessionController
    private let enabledFlag = OSAllocatedUnfairLock(initialState: true)
    private let callQueue = DispatchQueue(label: "unduck.call", qos: .userInteractive)
    private let sessionQueue = DispatchQueue(label: "unduck.session", qos: .userInitiated)
    private var timers: [DispatchSourceTimer] = []

    init() {
        let excluded = Selection.excludedBundles.union([Bundle.main.bundleIdentifier].compactMap { $0 })
        let call = self.call
        controller = SessionController(teardownAfter: 2, excluded: excluded) { device in
            try DeviceCompensator(deviceID: device, call: call, excludedBundles: excluded)
        }
    }

    var snapshot: ControllerSnapshot { controller.snapshot }

    var enabled: Bool {
        get { enabledFlag.withLock { $0 } }
        set { enabledFlag.withLock { $0 = newValue } }
    }

    func start() {
        let start = Date()
        timers = [
            timer(on: callQueue, every: 0.02) { [call] in call.isActive = AudioProcesses.callRunning() },
            timer(on: sessionQueue, every: 0.1) { [controller, enabledFlag] in
                controller.tick(clients: AudioProcesses.clients(), outputDevices: OutputDevice.allOutputs(),
                                now: Date().timeIntervalSince(start), enabled: enabledFlag.withLock { $0 })
            },
        ]
    }

    func shutdown() {
        timers.forEach { $0.cancel() }
        call.isActive = false
        sessionQueue.sync { controller.stopAll() }
    }

    private func timer(on queue: DispatchQueue, every seconds: Double, _ body: @escaping () -> Void) -> DispatchSourceTimer {
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now(), repeating: seconds)
        t.setEventHandler(handler: body)
        t.resume()
        return t
    }
}

/// Clean teardown on Ctrl-C / kill. Private taps die with the process anyway; this also stops the pilots at once.
func onTerminate(_ cleanup: @escaping () -> Void) -> [DispatchSourceSignal] {
    [SIGINT, SIGTERM, SIGHUP].map { sig in
        signal(sig, SIG_IGN)
        let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
        src.setEventHandler { cleanup(); exit(0) }
        src.resume()
        return src
    }
}
