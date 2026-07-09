import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Recovery coordinator")
struct RecoveryCoordinatorTests {
    @Test("Classifies every recording state with a concrete recovery action or rejection reason")
    func classifiesEveryRecordingState() async throws {
        let sessions = RecordingState.allCases.enumerated().map {
            index,
            state in
            fixtureSession(idSuffix: index + 1, state: state)
        }
        let store = RecoveryFixtureStore(sessions: sessions)
        let coordinator = RecoveryCoordinator(sessionStore: store)

        let result = try await coordinator.scan()

        #expect(
            result.recoverable.map { $0.session.state }
                == [.recording, .finalizing, .finalizingPartial, .queued]
        )
        #expect(
            result.recoverable.map(\.action)
                == [
                    .finalizeAsPartial,
                    .resumeFinalization,
                    .resumePartialFinalization,
                    .resumeProcessing,
                ]
        )
        #expect(
            result.unrecoverable.map { $0.session.state }
                == [.idle, .preparing, .blocked]
        )
        #expect(
            result.unrecoverable.map(\.reason)
                == [
                    .notInterrupted,
                    .interruptedBeforeRecordingStarted,
                    .blockedBeforeRecordingStarted,
                ]
        )
        #expect(
            result.decisions.map(\.session.id) == sessions.map(\.id)
        )
    }

    @Test("Returns an empty result when there are no interrupted sessions")
    func returnsEmptyResult() async throws {
        let store = RecoveryFixtureStore(sessions: [])
        let coordinator = RecoveryCoordinator(sessionStore: store)

        let result = try await coordinator.scan()

        #expect(result.decisions.isEmpty)
        #expect(result.recoverable.isEmpty)
        #expect(result.unrecoverable.isEmpty)
    }

    @Test("Propagates storage scan failures")
    func propagatesStorageScanFailures() async {
        let store = RecoveryFixtureStore(
            sessions: [],
            scanError: RecoveryFixtureError.injected
        )
        let coordinator = RecoveryCoordinator(sessionStore: store)

        await #expect(throws: RecoveryFixtureError.injected) {
            _ = try await coordinator.scan()
        }
    }

    @Test("Skips only the corrupt tail segment and recovers the session as partial")
    func skipsOnlyCorruptTailSegmentAndRecoversAsPartial() async throws {
        let session = fixtureSession(idSuffix: 10, state: .queued)
        let validMic0 = RecordingSegment(
            track: .microphone,
            index: 0,
            url: URL(filePath: "/sessions/\(session.id)/mic/segment-000000.caf")
        )
        let corruptMic1 = RecordingSegment(
            track: .microphone,
            index: 1,
            url: URL(filePath: "/sessions/\(session.id)/mic/segment-000001.caf")
        )
        let validRemote0 = RecordingSegment(
            track: .remote,
            index: 0,
            url: URL(filePath: "/sessions/\(session.id)/remote/segment-000000.caf")
        )
        let store = RecoveryFixtureStore(sessions: [session])
        let catalog = RecoveryFixtureSegmentCatalog(
            segments: [session.id: [validMic0, corruptMic1, validRemote0]]
        )
        let validator = RecoveryFixtureSegmentValidator(
            invalid: [
                corruptMic1.url: .unreadable
            ],
            frameCounts: [
                validMic0.url: 960_000,
                validRemote0.url: 960_000,
            ]
        )
        let coordinator = RecoveryCoordinator(
            sessionStore: store,
            segmentCatalog: catalog,
            segmentValidator: validator
        )

        let result = try await coordinator.scan()
        let recovered = try #require(result.recoverable.first)

        #expect(recovered.action == .resumePartialFinalization)
        #expect(recovered.validSegments.map(\.segment) == [validMic0, validRemote0])
        #expect(recovered.validSegments.map(\.frameCount) == [960_000, 960_000])
        #expect(
            recovered.discardedSegments
                == [
                    DiscardedRecordingSegment(
                        segment: corruptMic1,
                        reason: .unreadable
                    ),
                ]
        )
        #expect(result.unrecoverable.isEmpty)
    }

    @Test("Rejects a session when a corrupt segment is not the tail")
    func rejectsCorruptClosedSegment() async throws {
        let session = fixtureSession(idSuffix: 11, state: .queued)
        let corruptMic0 = RecordingSegment(
            track: .microphone,
            index: 0,
            url: URL(filePath: "/sessions/\(session.id)/mic/segment-000000.caf")
        )
        let validMic1 = RecordingSegment(
            track: .microphone,
            index: 1,
            url: URL(filePath: "/sessions/\(session.id)/mic/segment-000001.caf")
        )
        let store = RecoveryFixtureStore(sessions: [session])
        let catalog = RecoveryFixtureSegmentCatalog(
            segments: [session.id: [corruptMic0, validMic1]]
        )
        let validator = RecoveryFixtureSegmentValidator(
            invalid: [
                corruptMic0.url: .unreadable
            ],
            frameCounts: [
                validMic1.url: 960_000,
            ]
        )
        let coordinator = RecoveryCoordinator(
            sessionStore: store,
            segmentCatalog: catalog,
            segmentValidator: validator
        )

        let result = try await coordinator.scan()
        let rejected = try #require(result.unrecoverable.first)

        #expect(rejected.reason == .corruptClosedSegment)
        #expect(result.recoverable.isEmpty)
    }

    private func fixtureSession(
        idSuffix: Int,
        state: RecordingState
    ) -> RecordingSession {
        RecordingSession(
            id: UUID(
                uuidString:
                    "10000000-0000-0000-0000-\(String(format: "%012d", idSuffix))"
            )!,
            state: state,
            startedAt: Date(timeIntervalSince1970: 1_788_400_000 + Double(idSuffix)),
            endedAt: state == .recording ? nil : Date(
                timeIntervalSince1970: 1_788_400_600 + Double(idSuffix)
            ),
            source: NagrywaczCore.AudioSource(
                id: "conference:chrome",
                bundleIdentifier: "com.google.Chrome",
                displayName: "Google Chrome",
                processObjectIDs: [101],
                processIdentifiers: [2_001]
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
}

private actor RecoveryFixtureStore: SessionStoring {
    private let sessions: [RecordingSession]
    private let scanError: Error?

    init(
        sessions: [RecordingSession],
        scanError: Error? = nil
    ) {
        self.sessions = sessions
        self.scanError = scanError
    }

    func save(_ session: RecordingSession) async throws {}

    func load(id: UUID) async throws -> RecordingSession {
        try #require(sessions.first { $0.id == id })
    }

    func append(
        _ event: SessionJournalEvent,
        to sessionID: UUID
    ) async throws {}

    func events(for sessionID: UUID) async throws -> [SessionJournalEvent] {
        []
    }

    func recoverableSessions() async throws -> [RecordingSession] {
        if let scanError {
            throw scanError
        }
        return sessions
    }
}

private enum RecoveryFixtureError: Error, Equatable {
    case injected
}

private struct RecoveryFixtureSegmentCatalog: RecordingSegmentCataloging {
    let segments: [UUID: [RecordingSegment]]

    func segments(for session: RecordingSession) async throws -> [RecordingSegment] {
        segments[session.id, default: []]
    }
}

private struct RecoveryFixtureSegmentValidator: RecordingSegmentValidating {
    let invalid: [URL: RecordingSegmentInvalidReason]
    let frameCounts: [URL: Int64]

    func validate(
        _ segment: RecordingSegment
    ) async throws -> RecordingSegmentValidation {
        if let reason = invalid[segment.url] {
            return .invalid(reason)
        }
        return .valid(frameCount: frameCounts[segment.url, default: 1])
    }
}
