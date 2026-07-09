import CoreAudio
import Foundation
import NagrywaczAudio

public typealias ProcessTapAudioCallback = @Sendable (
    _ inputTime: AudioTimeStamp,
    _ inputData: UnsafePointer<AudioBufferList>
) -> Void

public protocol ProcessTapResourceManaging: Sendable {
    func createProcessTap(
        description: CATapDescription
    ) throws -> AudioObjectID

    func createAggregateDevice(
        forTap tapID: AudioObjectID
    ) throws -> AudioObjectID

    func startIO(
        on deviceID: AudioObjectID,
        callback: @escaping ProcessTapAudioCallback
    ) throws -> UInt64

    func stopIO(on deviceID: AudioObjectID, token: UInt64) throws
    func destroyAggregateDevice(_ deviceID: AudioObjectID) throws
    func destroyProcessTap(_ tapID: AudioObjectID) throws
}

public final class PrivateProcessTapCapture: @unchecked Sendable {
    private let backend: any ProcessTapResourceManaging
    private let descriptionFactory: PrivateProcessTapDescriptionFactory
    private let lock = NSLock()
    private var resources: Resources?

    public convenience init() {
        self.init(backend: CoreAudioProcessTapResourceManager())
    }

    public init(
        backend: any ProcessTapResourceManaging,
        descriptionFactory: PrivateProcessTapDescriptionFactory =
            PrivateProcessTapDescriptionFactory()
    ) {
        self.backend = backend
        self.descriptionFactory = descriptionFactory
    }

    deinit {
        try? stop()
    }

    public var state: PrivateProcessTapCaptureState {
        lock.withLock {
            guard let resources else {
                return .idle
            }
            return .running(
                tapID: resources.tapID,
                aggregateDeviceID: resources.aggregateDeviceID
            )
        }
    }

    public func start(
        processObjectIDs: [AudioObjectID],
        callback: @escaping ProcessTapAudioCallback
    ) throws {
        try lock.withLock {
            guard resources == nil else {
                throw PrivateProcessTapCaptureError.alreadyRunning
            }
            resources = try makeResources(
                processObjectIDs: processObjectIDs,
                callback: callback
            )
        }
    }

    public func start(
        processObjectIDs: [AudioObjectID],
        ringBuffer: SPSCAudioRingBuffer,
        streamFormat: AudioStreamBasicDescription
    ) throws {
        let ringWriter = ProcessTapRingBufferWriter(
            ringBuffer: ringBuffer,
            streamFormat: streamFormat
        )
        try start(processObjectIDs: processObjectIDs) {
            inputTime,
            inputData in
            ringWriter.write(
                inputTime: inputTime,
                inputData: inputData
            )
        }
    }

    public func update(
        processObjectIDs: [AudioObjectID]
    ) throws {
        try lock.withLock {
            guard let previousResources = resources else {
                throw PrivateProcessTapCaptureError.notRunning
            }

            let replacementResources = try makeResources(
                processObjectIDs: processObjectIDs,
                callback: previousResources.callback
            )
            resources = replacementResources

            if let error = release(previousResources) {
                throw error
            }
        }
    }

    public func stop() throws {
        try lock.withLock {
            guard let resources else {
                return
            }
            self.resources = nil

            if let error = release(resources) {
                throw error
            }
        }
    }

    private func makeResources(
        processObjectIDs: [AudioObjectID],
        callback: @escaping ProcessTapAudioCallback
    ) throws -> Resources {
        let description = try descriptionFactory.make(
            processObjectIDs: processObjectIDs
        )
        let tapID = try backend.createProcessTap(description: description)
        var aggregateDeviceID: AudioObjectID?

        do {
            let createdAggregateDeviceID =
                try backend.createAggregateDevice(forTap: tapID)
            aggregateDeviceID = createdAggregateDeviceID
            let ioToken = try backend.startIO(
                on: createdAggregateDeviceID,
                callback: callback
            )
            return Resources(
                tapID: tapID,
                aggregateDeviceID: createdAggregateDeviceID,
                ioToken: ioToken,
                callback: callback
            )
        } catch {
            if let aggregateDeviceID {
                try? backend.destroyAggregateDevice(aggregateDeviceID)
            }
            try? backend.destroyProcessTap(tapID)
            throw error
        }
    }

    private func release(_ resources: Resources) -> Error? {
        var firstError: Error?
        do {
            try backend.stopIO(
                on: resources.aggregateDeviceID,
                token: resources.ioToken
            )
        } catch {
            firstError = error
        }
        do {
            try backend.destroyAggregateDevice(
                resources.aggregateDeviceID
            )
        } catch {
            if firstError == nil {
                firstError = error
            }
        }
        do {
            try backend.destroyProcessTap(resources.tapID)
        } catch {
            if firstError == nil {
                firstError = error
            }
        }
        return firstError
    }

    private struct Resources {
        let tapID: AudioObjectID
        let aggregateDeviceID: AudioObjectID
        let ioToken: UInt64
        let callback: ProcessTapAudioCallback
    }
}

public enum PrivateProcessTapCaptureState: Sendable, Equatable {
    case idle
    case running(tapID: AudioObjectID, aggregateDeviceID: AudioObjectID)
}

public enum PrivateProcessTapCaptureError: Error, Sendable, Equatable {
    case alreadyRunning
    case notRunning
}
