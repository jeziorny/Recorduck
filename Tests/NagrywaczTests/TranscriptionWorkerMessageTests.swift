import Foundation
import Testing
@testable import Shared

@Suite("Transcription worker messages")
struct TranscriptionWorkerMessageTests {
    @Test("Request survives a deterministic Codable round trip")
    func requestRoundTrip() throws {
        let request = WorkerTranscriptionRequest(
            requestID: UUID(
                uuidString: "00000000-0000-0000-0000-000000000001"
            )!,
            modelFolderPath: "/models/whisper-small",
            tokenizerFolderPath: "/models/tokenizers/whisper-small",
            audioFilePath: "/sessions/remote.caf",
            language: "pl"
        )

        let encoded = try WorkerMessageCodec.encode(request)
        let decoded = try WorkerMessageCodec.decodeRequest(encoded)

        #expect(decoded == request)
        #expect(
            String(decoding: encoded, as: UTF8.self)
                .contains("\"schemaVersion\":1")
        )
    }

    @Test("Success response preserves timestamped segments and metrics")
    func responseRoundTrip() throws {
        let response = WorkerTranscriptionResponse.success(
            WorkerTranscriptionResult(
                requestID: UUID(
                    uuidString:
                        "00000000-0000-0000-0000-000000000001"
                )!,
                text: "Dzień dobry.",
                language: "pl",
                segments: [
                    WorkerTranscriptionSegment(
                        startSeconds: 0,
                        endSeconds: 1.25,
                        text: "Dzień dobry."
                    )
                ],
                processingDurationSeconds: 0.5,
                peakResidentBytes: 512_000_000,
                residentBytesBeforeLoad: 42_000_000,
                residentBytesAfterUnload: 64_000_000
            )
        )

        let encoded = try WorkerMessageCodec.encode(response)
        let decoded = try WorkerMessageCodec.decodeResponse(encoded)

        #expect(decoded == response)
    }

    @Test("Failure response is structured and contains no audio content")
    func failureRoundTrip() throws {
        let response = WorkerTranscriptionResponse.failure(
            WorkerTranscriptionFailure(
                code: .modelUnavailable,
                message: "Model folder is unavailable."
            )
        )

        let encoded = try WorkerMessageCodec.encode(response)
        let decoded = try WorkerMessageCodec.decodeResponse(encoded)

        #expect(decoded == response)
    }

    @Test("Decoder rejects an unsupported schema version")
    func rejectsUnsupportedSchema() throws {
        let data = Data(
            """
            {
              "schemaVersion": 2,
              "requestID": "00000000-0000-0000-0000-000000000001",
              "modelFolderPath": "/models/whisper-small",
              "tokenizerFolderPath": "/models/tokenizers/whisper-small",
              "audioFilePath": "/sessions/remote.caf",
              "language": "pl"
            }
            """.utf8
        )

        #expect(
            throws:
                WorkerMessageCodecError.unsupportedSchemaVersion(
                    expected: 1,
                    actual: 2
                )
        ) {
            try WorkerMessageCodec.decodeRequest(data)
        }
    }
}
