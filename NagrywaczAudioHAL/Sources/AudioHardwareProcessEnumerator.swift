import CoreAudio
import Foundation
import NagrywaczAudio

public struct AudioHardwareProcessEnumerator:
    AudioHardwareProcessEnumerating,
    Sendable
{
    public init() {}

    public func processes() throws -> [NagrywaczAudio.AudioHardwareProcess] {
        let objectIDs = try processObjectIDs()
        return try objectIDs.map { objectID in
            NagrywaczAudio.AudioHardwareProcess(
                objectID: objectID,
                pid: try processID(for: objectID),
                bundleID: processBundleID(for: objectID),
                isRunningOutput: try isRunningOutput(for: objectID)
            )
        }
    }

    private func processObjectIDs() throws -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        try check(
            AudioObjectGetPropertyDataSize(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &dataSize
            ),
            objectID: AudioObjectID(kAudioObjectSystemObject),
            selector: address.mSelector
        )

        let stride = UInt32(MemoryLayout<AudioObjectID>.stride)
        guard dataSize.isMultiple(of: stride) else {
            throw AudioHardwareProcessEnumerationError.invalidDataSize(dataSize)
        }

        var objectIDs = [AudioObjectID](
            repeating: kAudioObjectUnknown,
            count: Int(dataSize / stride)
        )
        if dataSize > 0 {
            try objectIDs.withUnsafeMutableBytes { buffer in
                guard let baseAddress = buffer.baseAddress else {
                    throw AudioHardwareProcessEnumerationError.invalidDataSize(dataSize)
                }
                try check(
                    AudioObjectGetPropertyData(
                        AudioObjectID(kAudioObjectSystemObject),
                        &address,
                        0,
                        nil,
                        &dataSize,
                        baseAddress
                    ),
                    objectID: AudioObjectID(kAudioObjectSystemObject),
                    selector: address.mSelector
                )
            }
        }

        return objectIDs.sorted()
    }

    private func processID(for objectID: AudioObjectID) throws -> pid_t {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var pid: pid_t = 0
        var dataSize = UInt32(MemoryLayout<pid_t>.size)
        try check(
            AudioObjectGetPropertyData(
                objectID,
                &address,
                0,
                nil,
                &dataSize,
                &pid
            ),
            objectID: objectID,
            selector: address.mSelector
        )
        return pid
    }

    private func processBundleID(for objectID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(objectID, &address) else {
            return nil
        }

        var unmanagedBundleID: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<CFString?>.size)
        let status = AudioObjectGetPropertyData(
            objectID,
            &address,
            0,
            nil,
            &dataSize,
            &unmanagedBundleID
        )
        guard status == noErr, let unmanagedBundleID else {
            return nil
        }
        return unmanagedBundleID.takeRetainedValue() as String
    }

    private func isRunningOutput(
        for objectID: AudioObjectID
    ) throws -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyIsRunningOutput,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var value: UInt32 = 0
        var dataSize = UInt32(MemoryLayout<UInt32>.size)
        try check(
            AudioObjectGetPropertyData(
                objectID,
                &address,
                0,
                nil,
                &dataSize,
                &value
            ),
            objectID: objectID,
            selector: address.mSelector
        )
        return value != 0
    }

    private func check(
        _ status: OSStatus,
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    ) throws {
        guard status == noErr else {
            throw AudioHardwareProcessEnumerationError.coreAudio(
                status: status,
                objectID: objectID,
                selector: selector
            )
        }
    }
}

public enum AudioHardwareProcessEnumerationError: Error, Sendable, Equatable {
    case coreAudio(
        status: OSStatus,
        objectID: AudioObjectID,
        selector: AudioObjectPropertySelector
    )
    case invalidDataSize(UInt32)
}
