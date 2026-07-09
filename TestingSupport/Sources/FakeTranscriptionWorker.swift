import Foundation
import Shared

public final class FakeTranscriptionWorker: NSObject, TranscriptionWorkerProtocol {
    private let lock = NSLock()
    private let pingResponse: String
    private let processResponse: Data
    private var storedPingCallCount = 0
    private var storedProcessCallCount = 0

    public init(
        pingResponse: String = "pong",
        processResponse: Data = Data()
    ) {
        self.pingResponse = pingResponse
        self.processResponse = processResponse
    }

    public var pingCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedPingCallCount
    }

    public var processCallCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return storedProcessCallCount
    }

    public func ping(reply: @escaping (String) -> Void) {
        lock.lock()
        storedPingCallCount += 1
        lock.unlock()
        reply(pingResponse)
    }

    public func process(
        _ request: Data,
        reply: @escaping (Data) -> Void
    ) {
        lock.lock()
        storedProcessCallCount += 1
        lock.unlock()
        reply(processResponse)
    }
}
