import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Domain protocol contracts")
struct DomainProtocolContractTests {
    @Test("SessionStoring can be implemented by a pure in-memory fake")
    func sessionStoringUsesDomainTypesOnly() async throws {
        let store = InMemorySessionStore()
        let session = fixtureSession()

        try await store.save(session)
        try await store.append(
            SessionJournalEvent(
                timestamp: session.startedAt,
                kind: .recordingStarted,
                message: "started"
            ),
            to: session.id
        )

        #expect(try await store.load(id: session.id) == session)
        #expect(try await store.recoverableSessions() == [session])
        #expect(try await store.events(for: session.id).map(\.kind) == [.recordingStarted])
    }

    @Test("ModelManaging reports local model lifecycle without ML imports")
    func modelManagingUsesDomainTypesOnly() async throws {
        let manager = FakeModelManager()

        #expect(await manager.status(for: .balanced) == .notDownloaded)

        let descriptor = try await manager.ensureModel(
            for: .balanced,
            progress: { progress in
                #expect(progress.preset == .balanced)
                #expect(progress.completedBytes <= progress.totalBytes)
            }
        )

        #expect(descriptor.preset == .balanced)
        #expect(descriptor.localPath == "/models/balanced")
        #expect(await manager.status(for: .balanced) == .ready(descriptor))

        try await manager.removeModel(for: .balanced)
        #expect(await manager.status(for: .balanced) == .notDownloaded)
    }

    @Test("TranscriptionEngine returns speaker-labelled segments")
    func transcriptionEngineUsesDomainTypesOnly() async throws {
        let engine = FakeTranscriptionEngine()
        let request = TranscriptionRequest(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000301")!,
            sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000302")!,
            track: .remote,
            audioFilePath: "/sessions/remote/000001.caf",
            locale: "pl-PL",
            preset: .balanced
        )

        let result = try await engine.transcribe(request)

        #expect(result.requestID == request.id)
        #expect(result.segments.map(\.speaker) == ["Rozmówca 1"])
        #expect(result.segments.map(\.text) == ["Dzień dobry"])
    }

    @Test("ProcessingQueue is a FIFO abstraction over ProcessingRequest")
    func processingQueueUsesDomainTypesOnly() async throws {
        let queue = InMemoryProcessingQueue()
        let first = processingRequest(idSuffix: 1)
        let second = processingRequest(idSuffix: 2)

        try await queue.enqueue(first)
        try await queue.enqueue(second)

        #expect(try await queue.peek() == first)
        #expect(try await queue.dequeue() == first)
        try await queue.update(
            requestID: first.id,
            progress: ProcessingProgress(
                requestID: first.id,
                state: .transcribing,
                fractionCompleted: 0.5,
                message: "ASR"
            )
        )
        #expect(try await queue.dequeue() == second)

        let progress = try await queue.progress(for: first.id)
        #expect(progress?.state == .transcribing)
        #expect(progress?.fractionCompleted == 0.5)
    }

    @Test("Processing payloads are Codable and preserve optional artifacts")
    func processingPayloadsRoundTrip() throws {
        let requestID = UUID(uuidString: "00000000-0000-0000-0000-000000000501")!
        let sessionID = UUID(uuidString: "00000000-0000-0000-0000-000000000502")!
        let result = ProcessingResult(
            requestID: requestID,
            sessionID: sessionID,
            completedAt: Date(timeIntervalSince1970: 1_788_200_000),
            audioFilePath: "/exports/nagranie.m4a",
            transcriptFilePath: "/exports/transkrypcja.md",
            metadataFilePath: "/exports/metadata.json"
        )
        let statuses: [ModelStatus] = [
            .notDownloaded,
            .downloading(
                ModelDownloadProgress(
                    preset: .lightweight,
                    completedBytes: 2,
                    totalBytes: 10
                )
            ),
            .ready(
                ModelDescriptor(
                    preset: .lightweight,
                    revision: "fixture",
                    localPath: "/models/lightweight",
                    byteCount: 10
                )
            ),
            .failed("checksum mismatch"),
        ]

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let resultData = try encoder.encode(result)
        let statusData = try encoder.encode(statuses)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode(ProcessingResult.self, from: resultData) == result)
        #expect(try decoder.decode([ModelStatus].self, from: statusData) == statuses)
    }

    private func fixtureSession() -> RecordingSession {
        RecordingSession(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000201")!,
            state: .queued,
            startedAt: Date(timeIntervalSince1970: 1_788_100_000),
            endedAt: Date(timeIntervalSince1970: 1_788_100_600),
            source: NagrywaczCore.AudioSource(
                id: "conference:chrome",
                bundleIdentifier: "com.google.Chrome",
                displayName: "Google Chrome"
            ),
            microphone: AudioDevice(
                id: "BuiltInMicrophoneDevice",
                displayName: "MacBook Pro Microphone"
            ),
            tracks: [.microphonePCM16kMono, .remotePCM16kMono],
            processing: .init(
                locale: "pl-PL",
                preset: .balanced,
                attempt: 0
            )
        )
    }

    private func processingRequest(idSuffix: Int) -> ProcessingRequest {
        ProcessingRequest(
            id: UUID(
                uuidString:
                    "00000000-0000-0000-0000-\(String(format: "%012d", idSuffix))"
            )!,
            sessionID: UUID(uuidString: "00000000-0000-0000-0000-000000000401")!,
            sessionDirectoryPath: "/sessions/\(idSuffix)",
            locale: "pl-PL",
            preset: .balanced
        )
    }
}

private actor InMemorySessionStore: SessionStoring {
    private var sessions: [UUID: RecordingSession] = [:]
    private var journal: [UUID: [SessionJournalEvent]] = [:]

    func save(_ session: RecordingSession) async throws {
        sessions[session.id] = session
    }

    func load(id: UUID) async throws -> RecordingSession {
        guard let session = sessions[id] else {
            throw FakeError.missing
        }
        return session
    }

    func append(
        _ event: SessionJournalEvent,
        to sessionID: UUID
    ) async throws {
        journal[sessionID, default: []].append(event)
    }

    func events(for sessionID: UUID) async throws -> [SessionJournalEvent] {
        journal[sessionID, default: []]
    }

    func recoverableSessions() async throws -> [RecordingSession] {
        sessions.values
            .filter { $0.state == .queued || $0.state == .finalizingPartial }
            .sorted { $0.startedAt < $1.startedAt }
    }
}

private actor FakeModelManager: ModelManaging {
    private var readyModels: [ModelPreset: ModelDescriptor] = [:]

    func status(for preset: ModelPreset) async -> ModelStatus {
        readyModels[preset].map(ModelStatus.ready) ?? .notDownloaded
    }

    func ensureModel(
        for preset: ModelPreset,
        progress: @Sendable (ModelDownloadProgress) async -> Void
    ) async throws -> ModelDescriptor {
        let descriptor = ModelDescriptor(
            preset: preset,
            revision: "fixture",
            localPath: "/models/\(preset.rawValue)",
            byteCount: 10
        )
        await progress(
            ModelDownloadProgress(
                preset: preset,
                completedBytes: 10,
                totalBytes: 10
            )
        )
        readyModels[preset] = descriptor
        return descriptor
    }

    func removeModel(for preset: ModelPreset) async throws {
        readyModels[preset] = nil
    }
}

private struct FakeTranscriptionEngine: TranscriptionEngine {
    func transcribe(
        _ request: TranscriptionRequest
    ) async throws -> TranscriptionResult {
        TranscriptionResult(
            requestID: request.id,
            segments: [
                TranscriptionSegment(
                    startSeconds: 0,
                    endSeconds: 1.2,
                    speaker: "Rozmówca 1",
                    text: "Dzień dobry"
                ),
            ]
        )
    }
}

private actor InMemoryProcessingQueue: ProcessingQueue {
    private var requests: [ProcessingRequest] = []
    private var progressByRequestID: [UUID: ProcessingProgress] = [:]

    func enqueue(_ request: ProcessingRequest) async throws {
        requests.append(request)
    }

    func peek() async throws -> ProcessingRequest? {
        requests.first
    }

    func dequeue() async throws -> ProcessingRequest? {
        requests.isEmpty ? nil : requests.removeFirst()
    }

    func update(
        requestID: UUID,
        progress: ProcessingProgress
    ) async throws {
        progressByRequestID[requestID] = progress
    }

    func progress(for requestID: UUID) async throws -> ProcessingProgress? {
        progressByRequestID[requestID]
    }
}

private enum FakeError: Error {
    case missing
}
