import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczCore
@testable import TestingSupport

@Suite("TestingSupport contracts")
struct TestingSupportContractTests {
    @Test("Manual clock advances deterministically")
    func manualClock() async {
        let start = Date(timeIntervalSince1970: 1_700_000_000)
        let clock = ManualTestClock(now: start)

        await clock.advance(by: 2.5)

        #expect(await clock.now() == start.addingTimeInterval(2.5))
    }

    @Test("UUID generator repeats the same sequence for the same seed")
    func deterministicUUIDGenerator() async {
        let first = DeterministicUUIDGenerator(seed: 42)
        let second = DeterministicUUIDGenerator(seed: 42)

        let firstSequence = [
            await first.next(),
            await first.next(),
            await first.next(),
        ]
        let secondSequence = [
            await second.next(),
            await second.next(),
            await second.next(),
        ]

        #expect(firstSequence == secondSequence)
        #expect(Set(firstSequence).count == firstSequence.count)
    }

    @Test("In-memory filesystem stores data and injects one-shot failures")
    func inMemoryFileSystem() async throws {
        let fileSystem = InMemoryFileSystem()
        let url = URL(fileURLWithPath: "/sessions/session.json")
        let payload = Data("session".utf8)

        try await fileSystem.write(payload, to: url)
        #expect(try await fileSystem.read(from: url) == payload)

        await fileSystem.failNext(.read)

        var receivedInjectedFailure = false
        do {
            _ = try await fileSystem.read(from: url)
        } catch TestFileSystemError.injected(.read) {
            receivedInjectedFailure = true
        }

        #expect(receivedInjectedFailure)
        #expect(try await fileSystem.read(from: url) == payload)
    }

    @Test("HTTP stub returns queued responses and records requests")
    func stubHTTPClient() async throws {
        let client = StubHTTPClient()
        let request = HTTPRequest(
            url: URL(string: "https://models.example.test/model.bin")!
        )
        let response = HTTPResponse(
            statusCode: 206,
            body: Data("chunk".utf8)
        )
        await client.enqueue(response)

        #expect(try await client.send(request) == response)
        #expect(await client.recordedRequests == [request])
    }

    @Test("Permission fake exposes configured status and records requests")
    func fakePermissions() async {
        let permissions = FakePermissionAuthorizer(
            statuses: [.microphone: .notDetermined]
        )

        #expect(
            await permissions.status(for: .microphone) == .notDetermined
        )
        await permissions.setResult(.authorized, for: .microphone)

        #expect(await permissions.request(.microphone) == .authorized)
        #expect(await permissions.requestedPermissions == [.microphone])
    }

    @Test("Audio fake emits chunks only while capturing")
    func fakeAudioCapturer() async throws {
        let capturer = FakeAudioCapturer()
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 8
        )
        let chunk = CapturedAudioChunk(
            pcmData: Data([0x01, 0x02]),
            sampleRate: 16_000,
            channelCount: 1,
            framePosition: 320,
            hostTime: 640
        )

        await capturer.start(ringBuffer: ringBuffer)
        #expect(await capturer.isCapturing)
        #expect(await capturer.emit(chunk))
        #expect(ringBuffer.metrics.writtenBufferCount == 1)

        await capturer.stop()
        #expect(await !capturer.isCapturing)
        #expect(await !capturer.emit(chunk))
    }

    @Test("Worker fake returns configured responses and counts calls")
    func fakeWorker() async {
        let processResponse = Data("response".utf8)
        let worker = FakeTranscriptionWorker(
            pingResponse: "test-pong",
            processResponse: processResponse
        )
        let response = await withCheckedContinuation { continuation in
            worker.ping { value in
                continuation.resume(returning: value)
            }
        }
        let processed = await withCheckedContinuation { continuation in
            worker.process(Data("request".utf8)) { value in
                continuation.resume(returning: value)
            }
        }

        #expect(response == "test-pong")
        #expect(processed == processResponse)
        #expect(worker.pingCallCount == 1)
        #expect(worker.processCallCount == 1)
    }

    @Test("In-memory filesystem serializes concurrent writers")
    func concurrentFileSystemAccess() async throws {
        let fileSystem = InMemoryFileSystem()

        try await withThrowingTaskGroup(of: Void.self) { group in
            for index in 0..<64 {
                group.addTask {
                    let url = URL(
                        fileURLWithPath: "/concurrent/\(index).bin"
                    )
                    try await fileSystem.write(
                        Data([UInt8(index)]),
                        to: url
                    )
                }
            }
            try await group.waitForAll()
        }

        for index in 0..<64 {
            let url = URL(fileURLWithPath: "/concurrent/\(index).bin")
            #expect(await fileSystem.fileExists(at: url))
        }
    }
}
