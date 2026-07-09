import Foundation

public protocol SessionStoring: Sendable {
    func save(_ session: RecordingSession) async throws
    func load(id: UUID) async throws -> RecordingSession
    func append(_ event: SessionJournalEvent, to sessionID: UUID) async throws
    func events(for sessionID: UUID) async throws -> [SessionJournalEvent]
    func recoverableSessions() async throws -> [RecordingSession]
}

public struct SessionJournalEvent:
    Codable,
    Sendable,
    Equatable
{
    public let timestamp: Date
    public let kind: Kind
    public let message: String

    public init(
        timestamp: Date,
        kind: Kind,
        message: String
    ) {
        self.timestamp = timestamp
        self.kind = kind
        self.message = message
    }
}

public extension SessionJournalEvent {
    enum Kind:
        String,
        Codable,
        Sendable,
        Equatable,
        CaseIterable
    {
        case recordingStarted
        case recordingStopped
        case recordingPartial
        case processingQueued
        case recoveryDetected
    }
}

public protocol ModelManaging: Sendable {
    func status(for preset: ModelPreset) async -> ModelStatus

    func ensureModel(
        for preset: ModelPreset,
        progress: @Sendable (ModelDownloadProgress) async -> Void
    ) async throws -> ModelDescriptor

    func removeModel(for preset: ModelPreset) async throws
}

public enum ModelStatus:
    Codable,
    Sendable,
    Equatable
{
    case notDownloaded
    case downloading(ModelDownloadProgress)
    case ready(ModelDescriptor)
    case failed(String)
}

public struct ModelDescriptor:
    Codable,
    Sendable,
    Equatable
{
    public let preset: ModelPreset
    public let revision: String
    public let localPath: String
    public let byteCount: Int64

    public init(
        preset: ModelPreset,
        revision: String,
        localPath: String,
        byteCount: Int64
    ) {
        self.preset = preset
        self.revision = revision
        self.localPath = localPath
        self.byteCount = byteCount
    }
}

public struct ModelDownloadProgress:
    Codable,
    Sendable,
    Equatable
{
    public let preset: ModelPreset
    public let completedBytes: Int64
    public let totalBytes: Int64

    public init(
        preset: ModelPreset,
        completedBytes: Int64,
        totalBytes: Int64
    ) {
        self.preset = preset
        self.completedBytes = completedBytes
        self.totalBytes = totalBytes
    }
}

public protocol TranscriptionEngine: Sendable {
    func transcribe(
        _ request: TranscriptionRequest
    ) async throws -> TranscriptionResult
}

public struct TranscriptionRequest:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public let id: UUID
    public let sessionID: UUID
    public let track: AudioTrack.Kind
    public let audioFilePath: String
    public let locale: String
    public let preset: ModelPreset

    public init(
        id: UUID,
        sessionID: UUID,
        track: AudioTrack.Kind,
        audioFilePath: String,
        locale: String,
        preset: ModelPreset
    ) {
        self.id = id
        self.sessionID = sessionID
        self.track = track
        self.audioFilePath = audioFilePath
        self.locale = locale
        self.preset = preset
    }
}

public struct TranscriptionResult:
    Codable,
    Sendable,
    Equatable
{
    public let requestID: UUID
    public let segments: [TranscriptionSegment]

    public init(
        requestID: UUID,
        segments: [TranscriptionSegment]
    ) {
        self.requestID = requestID
        self.segments = segments
    }
}

public struct TranscriptionSegment:
    Codable,
    Sendable,
    Equatable
{
    public let startSeconds: Double
    public let endSeconds: Double
    public let speaker: String
    public let text: String

    public init(
        startSeconds: Double,
        endSeconds: Double,
        speaker: String,
        text: String
    ) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.speaker = speaker
        self.text = text
    }
}

public protocol ProcessingQueue: Sendable {
    func enqueue(_ request: ProcessingRequest) async throws
    func peek() async throws -> ProcessingRequest?
    func dequeue() async throws -> ProcessingRequest?
    func update(
        requestID: UUID,
        progress: ProcessingProgress
    ) async throws
    func progress(for requestID: UUID) async throws -> ProcessingProgress?
}

public struct ProcessingRequest:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public let id: UUID
    public let sessionID: UUID
    public let sessionDirectoryPath: String
    public let locale: String
    public let preset: ModelPreset

    public init(
        id: UUID,
        sessionID: UUID,
        sessionDirectoryPath: String,
        locale: String,
        preset: ModelPreset
    ) {
        self.id = id
        self.sessionID = sessionID
        self.sessionDirectoryPath = sessionDirectoryPath
        self.locale = locale
        self.preset = preset
    }
}

public struct ProcessingProgress:
    Codable,
    Sendable,
    Equatable
{
    public let requestID: UUID
    public let state: ProcessingState
    public let fractionCompleted: Double
    public let message: String

    public init(
        requestID: UUID,
        state: ProcessingState,
        fractionCompleted: Double,
        message: String
    ) {
        self.requestID = requestID
        self.state = state
        self.fractionCompleted = fractionCompleted
        self.message = message
    }
}

public struct ProcessingResult:
    Codable,
    Sendable,
    Equatable
{
    public let requestID: UUID
    public let sessionID: UUID
    public let completedAt: Date
    public let audioFilePath: String?
    public let transcriptFilePath: String?
    public let metadataFilePath: String?

    public init(
        requestID: UUID,
        sessionID: UUID,
        completedAt: Date,
        audioFilePath: String?,
        transcriptFilePath: String?,
        metadataFilePath: String?
    ) {
        self.requestID = requestID
        self.sessionID = sessionID
        self.completedAt = completedAt
        self.audioFilePath = audioFilePath
        self.transcriptFilePath = transcriptFilePath
        self.metadataFilePath = metadataFilePath
    }
}
