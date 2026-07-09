import CoreAudio
import Foundation

public final class CoreAudioProcessTapResourceManager:
    ProcessTapResourceManaging,
    @unchecked Sendable
{
    private struct IOResource {
        let deviceID: AudioObjectID
        let ioProcID: AudioDeviceIOProcID
    }

    private let aggregateUIDProvider: @Sendable () -> String
    private let ioQueue: DispatchQueue
    private let lock = NSLock()
    private var nextIOToken: UInt64 = 1
    private var ioResources: [UInt64: IOResource] = [:]

    public init(
        aggregateUIDProvider: @escaping @Sendable () -> String = {
            UUID().uuidString
        },
        ioQueue: DispatchQueue = DispatchQueue(
            label: "pl.jakubjeziorny.Recorduck.process-tap-io",
            qos: .userInteractive
        )
    ) {
        self.aggregateUIDProvider = aggregateUIDProvider
        self.ioQueue = ioQueue
    }

    public func createProcessTap(
        description: CATapDescription
    ) throws -> AudioObjectID {
        var tapID = AudioObjectID(kAudioObjectUnknown)
        try check(
            AudioHardwareCreateProcessTap(description, &tapID),
            operation: "create process tap"
        )
        guard tapID != kAudioObjectUnknown else {
            throw CoreAudioProcessTapResourceError.invalidObjectID(
                operation: "create process tap"
            )
        }
        return tapID
    }

    public func createAggregateDevice(
        forTap tapID: AudioObjectID
    ) throws -> AudioObjectID {
        let tapUID = try readTapUID(tapID: tapID)
        let outputDeviceUID = try readDefaultOutputDeviceUID()
        let description: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Recorduck Process Tap",
            kAudioAggregateDeviceUIDKey:
                "pl.jakubjeziorny.Recorduck.tap.\(aggregateUIDProvider())",
            kAudioAggregateDeviceMainSubDeviceKey: outputDeviceUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [
                [kAudioSubDeviceUIDKey: outputDeviceUID],
            ],
            kAudioAggregateDeviceTapListKey: [
                [
                    kAudioSubTapUIDKey: tapUID,
                    kAudioSubTapDriftCompensationKey: true,
                ],
            ],
        ]
        var aggregateDeviceID = AudioObjectID(kAudioObjectUnknown)
        try check(
            AudioHardwareCreateAggregateDevice(
                description as CFDictionary,
                &aggregateDeviceID
            ),
            operation: "create aggregate device"
        )
        guard aggregateDeviceID != kAudioObjectUnknown else {
            throw CoreAudioProcessTapResourceError.invalidObjectID(
                operation: "create aggregate device"
            )
        }

        return aggregateDeviceID
    }

    public func startIO(
        on deviceID: AudioObjectID,
        callback: @escaping ProcessTapAudioCallback
    ) throws -> UInt64 {
        var ioProcID: AudioDeviceIOProcID?
        let ioBlock: AudioDeviceIOBlock = {
            _,
            inputData,
            inputTime,
            _,
            _ in
            callback(inputTime.pointee, inputData)
        }
        try check(
            AudioDeviceCreateIOProcIDWithBlock(
                &ioProcID,
                deviceID,
                ioQueue,
                ioBlock
            ),
            operation: "create IO proc"
        )
        guard let ioProcID else {
            throw CoreAudioProcessTapResourceError.missingIOProc
        }

        do {
            try check(
                AudioDeviceStart(deviceID, ioProcID),
                operation: "start aggregate device"
            )
        } catch {
            AudioDeviceDestroyIOProcID(deviceID, ioProcID)
            throw error
        }

        return lock.withLock {
            let token = nextIOToken
            nextIOToken &+= 1
            ioResources[token] = IOResource(
                deviceID: deviceID,
                ioProcID: ioProcID
            )
            return token
        }
    }

    public func stopIO(
        on deviceID: AudioObjectID,
        token: UInt64
    ) throws {
        let resource = try lock.withLock {
            guard
                let resource = ioResources.removeValue(forKey: token),
                resource.deviceID == deviceID
            else {
                throw CoreAudioProcessTapResourceError.invalidIOToken(token)
            }
            return resource
        }

        let stopStatus = AudioDeviceStop(deviceID, resource.ioProcID)
        let destroyStatus = AudioDeviceDestroyIOProcID(
            deviceID,
            resource.ioProcID
        )
        try check(stopStatus, operation: "stop aggregate device")
        try check(destroyStatus, operation: "destroy IO proc")
    }

    public func destroyAggregateDevice(
        _ deviceID: AudioObjectID
    ) throws {
        try check(
            AudioHardwareDestroyAggregateDevice(deviceID),
            operation: "destroy aggregate device"
        )
    }

    public func destroyProcessTap(_ tapID: AudioObjectID) throws {
        try check(
            AudioHardwareDestroyProcessTap(tapID),
            operation: "destroy process tap"
        )
    }

    private func readTapUID(tapID: AudioObjectID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioTapPropertyUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<CFString?>.size)
        try check(
            AudioObjectGetPropertyData(
                tapID,
                &address,
                0,
                nil,
                &dataSize,
                &unmanagedUID
            ),
            operation: "read tap UID"
        )
        guard let unmanagedUID else {
            throw CoreAudioProcessTapResourceError.missingTapUID(tapID)
        }
        return unmanagedUID.takeRetainedValue() as String
    }

    private func readDefaultOutputDeviceUID() throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioObjectID(kAudioObjectUnknown)
        var dataSize = UInt32(MemoryLayout<AudioObjectID>.size)
        try check(
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &dataSize,
                &deviceID
            ),
            operation: "read default output device"
        )
        guard deviceID != kAudioObjectUnknown else {
            throw CoreAudioProcessTapResourceError.invalidObjectID(
                operation: "read default output device"
            )
        }
        return try readDeviceUID(deviceID: deviceID)
    }

    private func readDeviceUID(deviceID: AudioObjectID) throws -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var unmanagedUID: Unmanaged<CFString>?
        var dataSize = UInt32(MemoryLayout<CFString?>.size)
        try check(
            AudioObjectGetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                &dataSize,
                &unmanagedUID
            ),
            operation: "read output device UID"
        )
        guard let unmanagedUID else {
            throw CoreAudioProcessTapResourceError.missingDeviceUID(deviceID)
        }
        return unmanagedUID.takeRetainedValue() as String
    }

    private func check(_ status: OSStatus, operation: String) throws {
        guard status == noErr else {
            throw CoreAudioProcessTapResourceError.coreAudio(
                operation: operation,
                status: status
            )
        }
    }
}

public enum CoreAudioProcessTapResourceError:
    Error,
    Sendable,
    Equatable
{
    case coreAudio(operation: String, status: OSStatus)
    case invalidObjectID(operation: String)
    case missingTapUID(AudioObjectID)
    case missingDeviceUID(AudioObjectID)
    case missingIOProc
    case invalidIOToken(UInt64)
}
