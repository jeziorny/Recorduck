import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Audio hardware process monitor")
struct AudioHardwareProcessMonitorTests {
    @Test("Publishes the initial list and refreshes only after HAL events")
    func publishesInitialAndEventDrivenSnapshots() throws {
        let first = [process(objectID: 1, pid: 10)]
        let second = [process(objectID: 2, pid: 20)]
        let enumerator = StubAudioHardwareProcessEnumerator(result: .success(first))
        let listener = StubAudioProcessListChangeListener()
        let recorder = ProcessUpdateRecorder()
        let monitor = AudioHardwareProcessMonitor(
            enumerator: enumerator,
            changeListener: listener
        )

        try monitor.start { recorder.append($0) }

        #expect(recorder.successes == [first])
        #expect(enumerator.callCount == 1)

        enumerator.result = .success(second)
        listener.emit()

        #expect(recorder.successes == [first, second])
        #expect(enumerator.callCount == 2)
    }

    @Test("A transient enumeration error does not stop later updates")
    func recoversAfterTransientEnumerationError() throws {
        let enumerator = StubAudioHardwareProcessEnumerator(
            result: .failure(TestFailure.transient)
        )
        let listener = StubAudioProcessListChangeListener()
        let recorder = ProcessUpdateRecorder()
        let monitor = AudioHardwareProcessMonitor(
            enumerator: enumerator,
            changeListener: listener
        )

        try monitor.start { recorder.append($0) }
        #expect(recorder.failureCount == 1)

        let recovered = [process(objectID: 3, pid: 30)]
        enumerator.result = .success(recovered)
        listener.emit()

        #expect(recorder.successes == [recovered])
        #expect(recorder.failureCount == 1)
    }

    @Test("Stop unregisters the HAL listener and suppresses later updates")
    func stopUnregistersListener() throws {
        let enumerator = StubAudioHardwareProcessEnumerator(
            result: .success([process(objectID: 4, pid: 40)])
        )
        let listener = StubAudioProcessListChangeListener()
        let recorder = ProcessUpdateRecorder()
        let monitor = AudioHardwareProcessMonitor(
            enumerator: enumerator,
            changeListener: listener
        )
        try monitor.start { recorder.append($0) }

        monitor.stop()
        listener.emit()

        #expect(listener.stopCount == 1)
        #expect(recorder.successes.count == 1)
    }

    @Test("Starting an active monitor twice is rejected")
    func rejectsDuplicateStart() throws {
        let monitor = AudioHardwareProcessMonitor(
            enumerator: StubAudioHardwareProcessEnumerator(result: .success([])),
            changeListener: StubAudioProcessListChangeListener()
        )
        try monitor.start { _ in }

        #expect(throws: AudioHardwareProcessMonitorError.alreadyStarted) {
            try monitor.start { _ in }
        }
    }

    private func process(
        objectID: UInt32,
        pid: Int32
    ) -> AudioHardwareProcess {
        AudioHardwareProcess(
            objectID: objectID,
            pid: pid,
            bundleID: "com.example.fixture",
            isRunningOutput: true
        )
    }
}

private enum TestFailure: Error {
    case transient
}

private final class StubAudioHardwareProcessEnumerator:
    AudioHardwareProcessEnumerating,
    @unchecked Sendable
{
    private let lock = NSLock()
    private var storedResult: Result<[AudioHardwareProcess], Error>
    private var storedCallCount = 0

    init(result: Result<[AudioHardwareProcess], Error>) {
        storedResult = result
    }

    var result: Result<[AudioHardwareProcess], Error> {
        get { lock.withLock { storedResult } }
        set { lock.withLock { storedResult = newValue } }
    }

    var callCount: Int {
        lock.withLock { storedCallCount }
    }

    func processes() throws -> [AudioHardwareProcess] {
        try lock.withLock {
            storedCallCount += 1
            return try storedResult.get()
        }
    }
}

private final class StubAudioProcessListChangeListener:
    AudioProcessListChangeListening,
    @unchecked Sendable
{
    private let lock = NSLock()
    private var handler: (@Sendable () -> Void)?
    private var storedStopCount = 0

    var stopCount: Int {
        lock.withLock { storedStopCount }
    }

    func start(_ handler: @escaping @Sendable () -> Void) throws {
        lock.withLock { self.handler = handler }
    }

    func stop() {
        lock.withLock {
            handler = nil
            storedStopCount += 1
        }
    }

    func emit() {
        let currentHandler = lock.withLock { handler }
        currentHandler?()
    }
}

private final class ProcessUpdateRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var updates: [Result<[AudioHardwareProcess], Error>] = []

    var successes: [[AudioHardwareProcess]] {
        lock.withLock {
            updates.compactMap { try? $0.get() }
        }
    }

    var failureCount: Int {
        lock.withLock {
            updates.reduce(into: 0) { count, result in
                if case .failure = result {
                    count += 1
                }
            }
        }
    }

    func append(_ result: Result<[AudioHardwareProcess], Error>) {
        lock.withLock { updates.append(result) }
    }
}
