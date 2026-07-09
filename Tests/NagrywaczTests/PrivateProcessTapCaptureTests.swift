import CoreAudio
import Foundation
import Testing
@testable import NagrywaczAudioHAL

@Suite("Private process tap capture lifecycle")
struct PrivateProcessTapCaptureTests {
    @Test("Starts and releases resources in strict reverse order")
    func startsAndStopsInReverseOrder() throws {
        let backend = StubProcessTapResourceManager()
        let capture = PrivateProcessTapCapture(backend: backend)

        try capture.start(processObjectIDs: [9, 3]) { _, _ in }

        #expect(
            capture.state
                == .running(tapID: 101, aggregateDeviceID: 201)
        )
        #expect(
            backend.events == [
                .createTap([3, 9]),
                .createAggregateDevice(tapID: 101),
                .startIO(deviceID: 201),
            ]
        )

        try capture.stop()

        #expect(capture.state == .idle)
        #expect(
            backend.events.suffix(3) == [
                .stopIO(deviceID: 201, token: 301),
                .destroyAggregateDevice(201),
                .destroyTap(101),
            ]
        )
        #expect(backend.liveResourceCount == 0)
    }

    @Test("Failure rolls back every resource already created")
    func rollsBackPartialStart() {
        let backend = StubProcessTapResourceManager(
            failurePoint: .startIO
        )
        let capture = PrivateProcessTapCapture(backend: backend)

        #expect(throws: StubFailure.requested) {
            try capture.start(processObjectIDs: [1]) { _, _ in }
        }

        #expect(capture.state == .idle)
        #expect(
            backend.events == [
                .createTap([1]),
                .createAggregateDevice(tapID: 101),
                .startIO(deviceID: 201),
                .destroyAggregateDevice(201),
                .destroyTap(101),
            ]
        )
        #expect(backend.liveResourceCount == 0)
    }

    @Test("A running capture rejects a second start")
    func rejectsDuplicateStart() throws {
        let capture = PrivateProcessTapCapture(
            backend: StubProcessTapResourceManager()
        )
        try capture.start(processObjectIDs: [1]) { _, _ in }

        #expect(throws: PrivateProcessTapCaptureError.alreadyRunning) {
            try capture.start(processObjectIDs: [2]) { _, _ in }
        }
    }

    @Test("One hundred start-stop cycles leave no resources")
    func survivesOneHundredCycles() throws {
        let backend = StubProcessTapResourceManager()
        let capture = PrivateProcessTapCapture(backend: backend)

        for processID in 1 ... 100 {
            try capture.start(
                processObjectIDs: [AudioObjectID(processID)]
            ) { _, _ in }
            try capture.stop()
        }

        #expect(capture.state == .idle)
        #expect(backend.liveResourceCount == 0)
        #expect(backend.startCount == 100)
        #expect(backend.stopCount == 100)
    }

    @Test("Updating starts replacement before releasing the previous tap")
    func updatesWithoutStoppingTheSessionFirst() throws {
        let backend = StubProcessTapResourceManager()
        let capture = PrivateProcessTapCapture(backend: backend)
        try capture.start(processObjectIDs: [1]) { _, _ in }

        try capture.update(processObjectIDs: [3, 2])

        #expect(
            capture.state
                == .running(tapID: 102, aggregateDeviceID: 202)
        )
        #expect(
            backend.events == [
                .createTap([1]),
                .createAggregateDevice(tapID: 101),
                .startIO(deviceID: 201),
                .createTap([2, 3]),
                .createAggregateDevice(tapID: 102),
                .startIO(deviceID: 202),
                .stopIO(deviceID: 201, token: 301),
                .destroyAggregateDevice(201),
                .destroyTap(101),
            ]
        )
        #expect(backend.liveResourceCount == 3)
    }

    @Test("A failed update keeps the previous tap running")
    func failedUpdatePreservesPreviousResources() throws {
        let backend = StubProcessTapResourceManager(
            failureOnStartIOCall: 2
        )
        let capture = PrivateProcessTapCapture(backend: backend)
        try capture.start(processObjectIDs: [1]) { _, _ in }

        #expect(throws: StubFailure.requested) {
            try capture.update(processObjectIDs: [2])
        }

        #expect(
            capture.state
                == .running(tapID: 101, aggregateDeviceID: 201)
        )
        #expect(
            backend.events.suffix(5) == [
                .createTap([2]),
                .createAggregateDevice(tapID: 102),
                .startIO(deviceID: 202),
                .destroyAggregateDevice(202),
                .destroyTap(102),
            ]
        )
        #expect(backend.liveResourceCount == 3)
    }
}

private enum StubFailure: Error {
    case requested
}

private enum StubFailurePoint {
    case startIO
}

private enum ResourceEvent: Equatable {
    case createTap([AudioObjectID])
    case createAggregateDevice(tapID: AudioObjectID)
    case startIO(deviceID: AudioObjectID)
    case stopIO(deviceID: AudioObjectID, token: UInt64)
    case destroyAggregateDevice(AudioObjectID)
    case destroyTap(AudioObjectID)
}

private final class StubProcessTapResourceManager:
    ProcessTapResourceManaging,
    @unchecked Sendable
{
    private let lock = NSLock()
    private let failurePoint: StubFailurePoint?
    private let failureOnStartIOCall: Int?
    private var storedEvents: [ResourceEvent] = []
    private var liveTaps: Set<AudioObjectID> = []
    private var liveDevices: Set<AudioObjectID> = []
    private var liveIOTokens: Set<UInt64> = []
    private var nextTapID: AudioObjectID = 101
    private var nextDeviceID: AudioObjectID = 201
    private var nextIOToken: UInt64 = 301
    private var startIOCallCount = 0

    init(
        failurePoint: StubFailurePoint? = nil,
        failureOnStartIOCall: Int? = nil
    ) {
        self.failurePoint = failurePoint
        self.failureOnStartIOCall = failureOnStartIOCall
    }

    var events: [ResourceEvent] {
        lock.withLock { storedEvents }
    }

    var liveResourceCount: Int {
        lock.withLock {
            liveTaps.count + liveDevices.count + liveIOTokens.count
        }
    }

    var startCount: Int {
        lock.withLock {
            storedEvents.count {
                if case .startIO = $0 { true } else { false }
            }
        }
    }

    var stopCount: Int {
        lock.withLock {
            storedEvents.count {
                if case .stopIO = $0 { true } else { false }
            }
        }
    }

    func createProcessTap(
        description: CATapDescription
    ) throws -> AudioObjectID {
        lock.withLock {
            let tapID = nextTapID
            nextTapID += 1
            storedEvents.append(.createTap(description.processes))
            liveTaps.insert(tapID)
            return tapID
        }
    }

    func createAggregateDevice(
        forTap tapID: AudioObjectID
    ) throws -> AudioObjectID {
        lock.withLock {
            let deviceID = nextDeviceID
            nextDeviceID += 1
            storedEvents.append(.createAggregateDevice(tapID: tapID))
            liveDevices.insert(deviceID)
            return deviceID
        }
    }

    func startIO(
        on deviceID: AudioObjectID,
        callback: @escaping ProcessTapAudioCallback
    ) throws -> UInt64 {
        try lock.withLock {
            storedEvents.append(.startIO(deviceID: deviceID))
            startIOCallCount += 1
            if
                failurePoint == .startIO
                    || failureOnStartIOCall == startIOCallCount
            {
                throw StubFailure.requested
            }
            let token = nextIOToken
            nextIOToken += 1
            liveIOTokens.insert(token)
            return token
        }
    }

    func stopIO(on deviceID: AudioObjectID, token: UInt64) throws {
        lock.withLock {
            storedEvents.append(.stopIO(deviceID: deviceID, token: token))
            liveIOTokens.remove(token)
        }
    }

    func destroyAggregateDevice(_ deviceID: AudioObjectID) throws {
        lock.withLock {
            storedEvents.append(.destroyAggregateDevice(deviceID))
            liveDevices.remove(deviceID)
        }
    }

    func destroyProcessTap(_ tapID: AudioObjectID) throws {
        lock.withLock {
            storedEvents.append(.destroyTap(tapID))
            liveTaps.remove(tapID)
        }
    }
}
