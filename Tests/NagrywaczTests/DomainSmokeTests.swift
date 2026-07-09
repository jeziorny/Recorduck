import Foundation
import Testing
@testable import NagrywaczCore
@testable import Shared

@Suite("Domain smoke tests")
struct DomainSmokeTests {
    @Test("Recording state survives Codable round-trip")
    func recordingStateRoundTrip() throws {
        let original = RecordingState.recording
        let encoded = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(RecordingState.self, from: encoded)

        #expect(decoded == original)
    }

    @Test("XPC service identifier stays stable")
    func xpcServiceIdentifier() {
        #expect(
            TranscriptionWorkerConstants.serviceName
                == "pl.jakubjeziorny.Recorduck.TranscriptionWorker"
        )
    }
}
