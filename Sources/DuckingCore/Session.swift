/// One CoreAudio client process as seen by the daemon.
public struct AudioClient: Sendable, Equatable {
    public var bundleID: String?
    public var runningOutput: Bool
    public var devices: [UInt32]

    public init(bundleID: String?, runningOutput: Bool, devices: [UInt32]) {
        self.bundleID = bundleID
        self.runningOutput = runningOutput
        self.devices = devices
    }
}

public enum Selection {
    public static let callBundle = "com.apple.avconferenced"

    /// Never tapped: the call itself, the telephony helper, and arkaudiod (Loopback monitor, not ducked:
    /// replaying it would only add latency). The daemon adds its own bundle ID.
    public static let excludedBundles: Set<String> = [
        "com.apple.FaceTime", callBundle, "com.apple.TelephonyUtilities", "com.rogueamoeba.arkaudiod",
    ]

    public static func callActive(_ clients: [AudioClient]) -> Bool {
        clients.contains { $0.bundleID == callBundle && $0.runningOutput }
    }

    /// Devices that currently carry audio from at least one non-excluded app, limited to `outputDevices`.
    public static func devicesToCompensate(_ clients: [AudioClient], excluded: Set<String>,
                                           outputDevices: Set<UInt32>) -> Set<UInt32> {
        var result = Set<UInt32>()
        for c in clients where c.runningOutput && !(c.bundleID.map(excluded.contains) ?? false) {
            result.formUnion(c.devices.filter(outputDevices.contains))
        }
        return result
    }
}

/// Session lifetime: starts with the call, ends only after the call audio stayed off for `teardownAfter`
/// seconds, so FaceTime's short I/O restarts don't tear the taps down and up again.
public struct SessionPolicy: Sendable {
    public enum Action: Equatable { case none, start, stop }

    public private(set) var running = false
    private let teardownAfter: Double
    private var inactiveSince: Double?

    public init(teardownAfter: Double) { self.teardownAfter = teardownAfter }

    public mutating func update(callActive: Bool, now: Double) -> Action {
        if callActive {
            inactiveSince = nil
            guard !running else { return .none }
            running = true
            return .start
        }
        guard running else { return .none }
        let since = inactiveSince ?? now
        inactiveSince = since
        guard now - since >= teardownAfter else { return .none }
        running = false
        inactiveSince = nil
        return .stop
    }
}
