import CoreAudio
import DuckingCore
import Foundation

enum AudioError: LocalizedError {
    case tap(OSStatus)
    case aggregate(OSStatus)
    case io(String, OSStatus)
    case deviceNotFound(String)
    case pilot(String)

    var errorDescription: String? {
        switch self {
        case .tap(let st): "\(L10n.text(.errorTap)) (\(st))"
        case .aggregate(let st): "\(L10n.text(.errorAggregate)) (\(st))"
        case .io(let what, let st): "\(L10n.text(.errorIO)) (\(what) \(st))"
        case .deviceNotFound(let uid): "\(L10n.text(.errorDevice)) (\(uid))"
        case .pilot(let detail): "\(L10n.text(.errorPilot)) (\(detail))"
        }
    }
}

let systemObject = AudioObjectID(kAudioObjectSystemObject)

func address(_ sel: AudioObjectPropertySelector,
             _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: sel, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func property<T>(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector, _ initial: T,
                 scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> T? {
    var a = address(sel, scope)
    var value = initial
    var size = UInt32(MemoryLayout<T>.size)
    let st = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(obj, &a, 0, nil, &size, $0) }
    return st == noErr ? value : nil
}

func stringProperty(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector) -> String? {
    var a = address(sel)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &value) == noErr, let v = value else { return nil }
    return v.takeRetainedValue() as String
}

func arrayProperty(_ obj: AudioObjectID, _ sel: AudioObjectPropertySelector,
                   scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [AudioObjectID] {
    var a = address(sel, scope)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(obj, &a, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
    guard AudioObjectGetPropertyData(obj, &a, 0, nil, &size, &ids) == noErr else { return [] }
    return Array(ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size))
}

func hostTicks(_ seconds: Double) -> UInt64 {
    var tb = mach_timebase_info_data_t()
    mach_timebase_info(&tb)
    return UInt64(seconds * 1e9 * Double(tb.denom) / Double(tb.numer))
}

struct OutputDevice {
    let id: AudioDeviceID
    let name: String
    let uid: String

    init?(id: AudioDeviceID) {
        guard let uid = stringProperty(id, kAudioDevicePropertyDeviceUID) else { return nil }
        self.id = id
        self.uid = uid
        name = stringProperty(id, kAudioObjectPropertyName) ?? uid
    }

    init(uid: String) throws {
        var a = address(kAudioHardwarePropertyTranslateUIDToDevice)
        var cfUID = uid as CFString
        var id = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let st = withUnsafeMutablePointer(to: &cfUID) {
            AudioObjectGetPropertyData(systemObject, &a, UInt32(MemoryLayout<CFString>.size), $0, &size, &id)
        }
        guard st == noErr, id != kAudioObjectUnknown, let d = OutputDevice(id: id) else { throw AudioError.deviceNotFound(uid) }
        self = d
    }

    static func systemDefault() throws -> OutputDevice {
        guard let id = property(systemObject, kAudioHardwarePropertyDefaultOutputDevice, AudioDeviceID(0)),
              let d = OutputDevice(id: id) else { throw AudioError.deviceNotFound("default") }
        return d
    }

    /// Input streams come first in the aggregate's input buffer list, the tap stream after them.
    var inputStreamCount: Int { arrayProperty(id, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeInput).count }

    /// Real devices with output streams; aggregates are skipped, ours included.
    static func allOutputs() -> Set<AudioDeviceID> {
        Set(arrayProperty(systemObject, kAudioHardwarePropertyDevices).filter { id in
            !arrayProperty(id, kAudioDevicePropertyStreams, scope: kAudioObjectPropertyScopeOutput).isEmpty
                && property(id, kAudioDevicePropertyTransportType, UInt32(0)) != kAudioDeviceTransportTypeAggregate
        })
    }
}

enum AudioProcesses {
    /// Audio object of a process; it only exists once the process does audio I/O, hence the wait.
    static func object(pid: pid_t, waitSeconds: Double = 3) -> AudioObjectID? {
        let deadline = Date().addingTimeInterval(waitSeconds)
        var pidVar = pid
        repeat {
            var a = address(kAudioHardwarePropertyTranslatePIDToProcessObject)
            var obj = AudioObjectID(kAudioObjectUnknown)
            var size = UInt32(MemoryLayout<AudioObjectID>.size)
            let st = AudioObjectGetPropertyData(systemObject, &a, UInt32(MemoryLayout<pid_t>.size), &pidVar, &size, &obj)
            if st == noErr && obj != kAudioObjectUnknown { return obj }
            Thread.sleep(forTimeInterval: 0.05)
        } while Date() < deadline
        return nil
    }

    static func all() -> [AudioObjectID] { arrayProperty(systemObject, kAudioHardwarePropertyProcessObjectList) }

    static func client(_ obj: AudioObjectID) -> AudioClient {
        AudioClient(bundleID: stringProperty(obj, kAudioProcessPropertyBundleID),
                    runningOutput: isRunningOutput(obj),
                    devices: arrayProperty(obj, kAudioProcessPropertyDevices, scope: kAudioObjectPropertyScopeOutput))
    }

    static func clients() -> [AudioClient] { all().map(client) }

    /// Cheap check for the 20 ms call poll: only the processes of the call daemon.
    static func callRunning() -> Bool {
        all().contains { stringProperty($0, kAudioProcessPropertyBundleID) == Selection.callBundle && isRunningOutput($0) }
    }

    static func isRunningOutput(_ obj: AudioObjectID) -> Bool {
        (property(obj, kAudioProcessPropertyIsRunningOutput, UInt32(0)) ?? 0) != 0
    }
}
