import Foundation

public struct WorkerTranscriptionRequest:
    Codable,
    Equatable,
    Sendable
{
    public let schemaVersion: Int
    public let requestID: UUID
    public let modelFolderPath: String
    public let tokenizerFolderPath: String
    public let audioFilePath: String
    public let language: String

    public init(
        schemaVersion: Int = WorkerMessageCodec.currentSchemaVersion,
        requestID: UUID,
        modelFolderPath: String,
        tokenizerFolderPath: String,
        audioFilePath: String,
        language: String
    ) {
        self.schemaVersion = schemaVersion
        self.requestID = requestID
        self.modelFolderPath = modelFolderPath
        self.tokenizerFolderPath = tokenizerFolderPath
        self.audioFilePath = audioFilePath
        self.language = language
    }
}

public struct WorkerTranscriptionSegment:
    Codable,
    Equatable,
    Sendable
{
    public let startSeconds: Double
    public let endSeconds: Double
    public let text: String

    public init(
        startSeconds: Double,
        endSeconds: Double,
        text: String
    ) {
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.text = text
    }
}

public struct WorkerTranscriptionResult:
    Codable,
    Equatable,
    Sendable
{
    public let requestID: UUID
    public let text: String
    public let language: String
    public let segments: [WorkerTranscriptionSegment]
    public let processingDurationSeconds: Double
    public let peakResidentBytes: UInt64
    public let residentBytesBeforeLoad: UInt64
    public let residentBytesAfterUnload: UInt64

    public init(
        requestID: UUID,
        text: String,
        language: String,
        segments: [WorkerTranscriptionSegment],
        processingDurationSeconds: Double,
        peakResidentBytes: UInt64,
        residentBytesBeforeLoad: UInt64,
        residentBytesAfterUnload: UInt64
    ) {
        self.requestID = requestID
        self.text = text
        self.language = language
        self.segments = segments
        self.processingDurationSeconds = processingDurationSeconds
        self.peakResidentBytes = peakResidentBytes
        self.residentBytesBeforeLoad = residentBytesBeforeLoad
        self.residentBytesAfterUnload = residentBytesAfterUnload
    }
}

public enum WorkerTranscriptionFailureCode:
    String,
    Codable,
    Equatable,
    Sendable
{
    case malformedRequest
    case unsupportedSchema
    case modelUnavailable
    case tokenizerUnavailable
    case audioUnavailable
    case transcriptionFailed
    case encodingFailed
}

public struct WorkerTranscriptionFailure:
    Codable,
    Equatable,
    Sendable
{
    public let code: WorkerTranscriptionFailureCode
    public let message: String

    public init(
        code: WorkerTranscriptionFailureCode,
        message: String
    ) {
        self.code = code
        self.message = message
    }
}

public enum WorkerTranscriptionOutcome:
    Codable,
    Equatable,
    Sendable
{
    case success(WorkerTranscriptionResult)
    case failure(WorkerTranscriptionFailure)
}

public struct WorkerTranscriptionResponse:
    Codable,
    Equatable,
    Sendable
{
    public let schemaVersion: Int
    public let outcome: WorkerTranscriptionOutcome

    public static func success(
        _ result: WorkerTranscriptionResult
    ) -> Self {
        Self(
            schemaVersion: WorkerMessageCodec.currentSchemaVersion,
            outcome: .success(result)
        )
    }

    public static func failure(
        _ failure: WorkerTranscriptionFailure
    ) -> Self {
        Self(
            schemaVersion: WorkerMessageCodec.currentSchemaVersion,
            outcome: .failure(failure)
        )
    }

    public init(
        schemaVersion: Int = WorkerMessageCodec.currentSchemaVersion,
        outcome: WorkerTranscriptionOutcome
    ) {
        self.schemaVersion = schemaVersion
        self.outcome = outcome
    }
}

public enum WorkerMessageCodecError: Error, Equatable, Sendable {
    case unsupportedSchemaVersion(expected: Int, actual: Int)
}

public enum WorkerMessageCodec {
    public static let currentSchemaVersion = 1

    public static func encode<T: Encodable>(
        _ message: T
    ) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(message)
    }

    public static func decodeRequest(
        _ data: Data
    ) throws -> WorkerTranscriptionRequest {
        let request = try JSONDecoder().decode(
            WorkerTranscriptionRequest.self,
            from: data
        )
        try validate(schemaVersion: request.schemaVersion)
        return request
    }

    public static func decodeResponse(
        _ data: Data
    ) throws -> WorkerTranscriptionResponse {
        let response = try JSONDecoder().decode(
            WorkerTranscriptionResponse.self,
            from: data
        )
        try validate(schemaVersion: response.schemaVersion)
        return response
    }

    private static func validate(schemaVersion: Int) throws {
        guard schemaVersion == currentSchemaVersion else {
            throw WorkerMessageCodecError.unsupportedSchemaVersion(
                expected: currentSchemaVersion,
                actual: schemaVersion
            )
        }
    }
}
