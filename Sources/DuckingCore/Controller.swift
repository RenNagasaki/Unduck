import Foundation
import os

public struct DeviceStatus: Sendable, Equatable {
    public var device: UInt32
    public var name: String
    public var duckingDb: Double
    public var gainDb: Double
    public var limited: Int

    public init(device: UInt32, name: String, duckingDb: Double = 0, gainDb: Double = 0, limited: Int = 0) {
        self.device = device
        self.name = name
        self.duckingDb = duckingDb
        self.gainDb = gainDb
        self.limited = limited
    }
}

/// Compensation of one output device (tap, pilot, replay). Owned by the controller, which stops it.
public protocol Compensating: AnyObject {
    var status: DeviceStatus { get }
    /// Set when the device can no longer be compensated safely; the controller then tears it down.
    var failure: String? { get }
    func stop()
}

public struct ControllerSnapshot: Sendable, Equatable {
    public var enabled = true
    public var callActive = false
    public var session = false
    public var devices: [DeviceStatus] = []
    public var errors: [String] = []

    public init() {}
}

/// Decides which devices are compensated: only during a call, every output device that carries audio
/// from a non-excluded app, rebuilt as that set changes. A device that failed is not retried until the
/// next call, so a broken device cannot cause a tap create/destroy loop.
public final class SessionController: @unchecked Sendable {
    private var policy: SessionPolicy
    private let teardownAfter: Double
    private let excluded: Set<String>
    private let make: (UInt32) throws -> Compensating
    private var active: [UInt32: Compensating] = [:]
    private var failed: Set<UInt32> = []
    private var errors: [String] = []
    private let published = OSAllocatedUnfairLock(initialState: ControllerSnapshot())

    public init(teardownAfter: Double, excluded: Set<String>, make: @escaping (UInt32) throws -> Compensating) {
        self.teardownAfter = teardownAfter
        policy = SessionPolicy(teardownAfter: teardownAfter)
        self.excluded = excluded
        self.make = make
    }

    public var snapshot: ControllerSnapshot { published.withLock { $0 } }

    /// Call from one serial queue only.
    public func tick(clients: [AudioClient], outputDevices: Set<UInt32>, now: Double, enabled: Bool) {
        let callActive = Selection.callActive(clients)
        if !enabled {
            stopAll()
            policy = SessionPolicy(teardownAfter: teardownAfter)
        } else {
            if policy.update(callActive: callActive, now: now) == .start {
                errors = []
                failed = []
            }
            if policy.running {
                reconcile(Selection.devicesToCompensate(clients, excluded: excluded, outputDevices: outputDevices))
            } else {
                stopAll()
            }
        }
        var s = ControllerSnapshot()
        s.enabled = enabled
        s.callActive = callActive
        s.session = policy.running
        s.devices = active.values.map(\.status).sorted { $0.device < $1.device }
        s.errors = errors
        let result = s
        published.withLock { $0 = result }
    }

    public func stopAll() {
        for c in active.values { c.stop() }
        active = [:]
    }

    private func reconcile(_ wanted: Set<UInt32>) {
        for (device, c) in active {
            if let reason = c.failure {
                record("\(c.status.name): \(reason)")
                failed.insert(device)
            } else if wanted.contains(device) {
                continue
            }
            c.stop()
            active[device] = nil
        }
        for device in wanted.subtracting(active.keys).subtracting(failed).sorted() {
            do {
                active[device] = try make(device)
            } catch {
                record(error.localizedDescription)
                failed.insert(device)
            }
        }
    }

    private func record(_ message: String) {
        if !errors.contains(message) { errors.append(message) }
    }
}
