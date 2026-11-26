import CoreAudio
import Foundation
import os

typealias IOBlock = (UnsafeMutableAudioBufferListPointer, UnsafeMutableAudioBufferListPointer, UInt64) -> Void

/// Process tap inside a private aggregate device whose main sub-device is `device`.
/// Input buffers: the device's own input streams first (Loopback devices have some), the tap stream
/// last (`tapBuffer`). The aggregate's outputs are the device's outputs, so the IOProc can also play.
final class TapAggregate: @unchecked Sendable {
    let tapID: AudioObjectID
    let aggregateID: AudioObjectID
    let format: AudioStreamBasicDescription
    let tapBuffer: Int
    private var procID: AudioDeviceIOProcID?
    private let layoutBroken = OSAllocatedUnfairLock(initialState: false)
    private var destroyed = false

    init(_ desc: CATapDescription, device: OutputDevice) throws {
        desc.uuid = UUID()
        desc.isPrivate = true
        var tap = AudioObjectID(kAudioObjectUnknown)
        var st = AudioHardwareCreateProcessTap(desc, &tap)
        guard st == noErr else { throw AudioError.tap(st) }
        guard let fmt = property(tap, kAudioTapPropertyFormat, AudioStreamBasicDescription()) else {
            AudioHardwareDestroyProcessTap(tap)
            throw AudioError.tap(-1)
        }
        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "unduck",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: device.uid,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: device.uid]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true,
                                               kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var aggID = AudioObjectID(kAudioObjectUnknown)
        st = AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID)
        guard st == noErr else {
            AudioHardwareDestroyProcessTap(tap)
            throw AudioError.aggregate(st)
        }
        tapID = tap
        format = fmt
        aggregateID = aggID
        tapBuffer = device.inputStreamCount
    }

    var isLayoutBroken: Bool { layoutBroken.withLock { $0 } }

    /// The tap buffer must sit exactly where expected; otherwise we would replay the device's input
    /// (feedback) or the wrong stream. On a mismatch the output stays silent and `isLayoutBroken` is set,
    /// so the owner tears the tap down and the sources are unmuted again.
    func start(_ io: @escaping IOBlock) throws {
        let expected = tapBuffer + (format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
            ? Int(format.mChannelsPerFrame) : 1)
        let tapChannels = Int(format.mChannelsPerFrame)
        let nonInterleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let broken = layoutBroken
        var checked = false
        var st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggregateID, nil) { _, input, _, output, outTime in
            let inList = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            let outList = UnsafeMutableAudioBufferListPointer(output)
            if !checked {
                let ok = inList.count == expected
                    && (nonInterleaved || Int(inList[expected - 1].mNumberChannels) == tapChannels)
                if !ok { broken.withLock { $0 = true } }
                checked = true
            }
            if broken.withLock({ $0 }) {
                for b in outList { if let d = b.mData { memset(d, 0, Int(b.mDataByteSize)) } }
                return
            }
            io(inList, outList, outTime.pointee.mHostTime)
        }
        guard st == noErr else { throw AudioError.io("AudioDeviceCreateIOProcID", st) }
        st = AudioDeviceStart(aggregateID, procID)
        guard st == noErr else { throw AudioError.io("AudioDeviceStart", st) }
    }

    func destroy() {
        guard !destroyed else { return }
        destroyed = true
        if let p = procID { AudioDeviceStop(aggregateID, p); AudioDeviceDestroyIOProcID(aggregateID, p) }
        AudioHardwareDestroyAggregateDevice(aggregateID)
        AudioHardwareDestroyProcessTap(tapID)
    }

    deinit { destroy() }
}
