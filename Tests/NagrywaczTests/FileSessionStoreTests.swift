import Foundation
import Testing
@testable import NagrywaczCore

@Suite("File session store")
struct FileSessionStoreTests {
    @Test("Save creates canonical session layout and round-trips session.json")
    func saveCreatesLayoutAndRoundTripsSession() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 1, state: .queued)

        try await store.save(session)

        let sessionDirectory = store.sessionDirectory(for: session.id)
        #expect(
            sessionDirectory.path.hasPrefix(
                root.appendingPathComponent("Sessions").path
            )
        )
        #expect(fileExists(sessionDirectory.appendingPathComponent("session.json")))
        #expect(fileExists(sessionDirectory.appendingPathComponent("journal.ndjson")))
        #expect(fileExists(sessionDirectory.appendingPathComponent("mic")))
        #expect(fileExists(sessionDirectory.appendingPathComponent("remote")))
        #expect(!fileExists(sessionDirectory.appendingPathComponent("session.json.partial")))

        let loaded = try await store.load(id: session.id)
        #expect(loaded == session)
        #expect(try await store.recoverableSessions() == [session])
    }

    @Test("Custom sessions directory stores sessions directly under that folder")
    func customSessionsDirectoryStoresSessionsDirectlyUnderFolder() async throws {
        let destination = try temporaryDirectory()
            .appendingPathComponent("Transkrypcje", isDirectory: true)
        let store = FileSessionStore(sessionsDirectory: destination)
        let session = fixtureSession(idSuffix: 11, state: .queued)

        try await store.save(session)

        let sessionDirectory = store.sessionDirectory(for: session.id)
        #expect(
            sessionDirectory.deletingLastPathComponent()
                == destination.standardizedFileURL.resolvingSymlinksInPath()
        )
        #expect(fileExists(sessionDirectory.appendingPathComponent("session.json")))
    }

    @Test("Journal is append-only NDJSON and redacts free-form messages")
    func journalIsAppendOnlyAndPrivacySafe() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 2, state: .queued)
        try await store.save(session)

        try await store.append(
            SessionJournalEvent(
                timestamp: session.startedAt,
                kind: .recordingStarted,
                message: "SECRET_SENTINEL_TRANSCRIPT_AUDIO_PCM Jan Kowalski"
            ),
            to: session.id
        )
        try await store.append(
            SessionJournalEvent(
                timestamp: session.startedAt.addingTimeInterval(1),
                kind: .processingQueued,
                message: "queued"
            ),
            to: session.id
        )

        let journalURL = store.sessionDirectory(for: session.id)
            .appendingPathComponent("journal.ndjson")
        let rawJournal = try String(contentsOf: journalURL, encoding: .utf8)
        let lines = rawJournal
            .split(separator: "\n", omittingEmptySubsequences: true)

        #expect(lines.count == 2)
        #expect(!rawJournal.contains("SECRET_SENTINEL"))
        #expect(!rawJournal.localizedCaseInsensitiveContains("transcript"))
        #expect(!rawJournal.localizedCaseInsensitiveContains("audio"))
        #expect(!rawJournal.localizedCaseInsensitiveContains("pcm"))
        #expect(!rawJournal.contains("Jan Kowalski"))
        #expect(
            try await store.events(for: session.id).map(\.kind)
                == [.recordingStarted, .processingQueued]
        )
        #expect(
            try await store.events(for: session.id).map(\.message)
                == ["", ""]
        )
    }

    @Test("Unsupported or corrupt session.json produces controlled errors")
    func unsupportedOrCorruptManifestProducesControlledErrors() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 3, state: .queued)
        try await store.save(session)
        let manifestURL = store.sessionDirectory(for: session.id)
            .appendingPathComponent("session.json")

        var unsupported = session
        unsupported = RecordingSession(
            schemaVersion: 999,
            id: unsupported.id,
            state: unsupported.state,
            startedAt: unsupported.startedAt,
            endedAt: unsupported.endedAt,
            source: unsupported.source,
            microphone: unsupported.microphone,
            tracks: unsupported.tracks,
            processing: unsupported.processing
        )
        try JSONEncoder.sessionManifest.encode(unsupported)
            .write(to: manifestURL)

        await #expect(
            throws: FileSessionStoreError.unsupportedSchemaVersion(999)
        ) {
            _ = try await store.load(id: session.id)
        }

        try Data("{not-json".utf8).write(to: manifestURL)
        await #expect(throws: FileSessionStoreError.corruptManifest) {
            _ = try await store.load(id: session.id)
        }
    }

    @Test("Missing session and empty journal return controlled results")
    func missingSessionAndEmptyJournalReturnControlledResults() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let missingID = UUID(
            uuidString: "00000000-0000-0000-0000-000000000099"
        )!

        await #expect(throws: FileSessionStoreError.missingSession(missingID)) {
            _ = try await store.load(id: missingID)
        }
        #expect(try await store.events(for: missingID).isEmpty)
        #expect(try await store.recoverableSessions().isEmpty)
    }

    @Test("Corrupt journal line produces a controlled error")
    func corruptJournalLineProducesControlledError() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 30, state: .queued)
        try await store.save(session)
        let journalURL = store.sessionDirectory(for: session.id)
            .appendingPathComponent("journal.ndjson")
        try Data("{not-json}\n".utf8).write(to: journalURL)

        await #expect(throws: FileSessionStoreError.corruptJournal) {
            _ = try await store.events(for: session.id)
        }
    }

    @Test("Recoverable sessions are sorted and ignore non-session entries")
    func recoverableSessionsAreSortedAndIgnoreNonSessionEntries() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let later = fixtureSession(idSuffix: 40, state: .queued)
        let earlier = fixtureSession(idSuffix: 41, state: .finalizingPartial)
        let idle = fixtureSession(idSuffix: 42, state: .idle)
        let earlierShifted = RecordingSession(
            id: earlier.id,
            state: earlier.state,
            startedAt: later.startedAt.addingTimeInterval(-60),
            endedAt: earlier.endedAt,
            source: earlier.source,
            microphone: earlier.microphone,
            tracks: earlier.tracks,
            processing: earlier.processing
        )

        try await store.save(later)
        try await store.save(earlierShifted)
        try await store.save(idle)
        try FileManager.default.createDirectory(
            at: root
                .appendingPathComponent("Sessions", isDirectory: true)
                .appendingPathComponent("not-a-uuid", isDirectory: true),
            withIntermediateDirectories: true
        )

        #expect(
            try await store.recoverableSessions().map(\.id)
                == [earlierShifted.id, later.id]
        )
    }

    @Test("Atomic writer failure never creates a complete manifest")
    func atomicWriterFailureDoesNotCreateCompleteManifest() async throws {
        let root = try temporaryDirectory()
        let failingStore = FileSessionStore(
            applicationSupportDirectory: root,
            atomicWriter: ThrowingAtomicWriter()
        )
        let session = fixtureSession(idSuffix: 4, state: .queued)

        await #expect(throws: TestStorageFailure.injected) {
            try await failingStore.save(session)
        }

        let manifestURL = failingStore.sessionDirectory(for: session.id)
            .appendingPathComponent("session.json")
        #expect(!fileExists(manifestURL))

        let workingStore = FileSessionStore(applicationSupportDirectory: root)
        try await workingStore.save(session)
        #expect(try await workingStore.load(id: session.id) == session)
    }

    @Test("POSIX atomic writer reports open and rename failures")
    func posixAtomicWriterReportsOpenAndRenameFailures() throws {
        let root = try temporaryDirectory()
        let writer = POSIXAtomicFileWriter()
        let missingParent = root
            .appendingPathComponent("missing", isDirectory: true)
            .appendingPathComponent("session.json")
        #expect(throws: FileSessionStoreError.atomicWriteFailed("open failed: 2")) {
            try writer.write(Data("{}".utf8), to: missingParent)
        }

        let directoryDestination = root
            .appendingPathComponent("directory-destination", isDirectory: true)
        try FileManager.default.createDirectory(
            at: directoryDestination,
            withIntermediateDirectories: true
        )
        var receivedRenameFailure = false
        do {
            try writer.write(Data("{}".utf8), to: directoryDestination)
        } catch FileSessionStoreError.atomicWriteFailed(let message) {
            receivedRenameFailure = message.hasPrefix("rename failed:")
        }
        #expect(receivedRenameFailure)
    }

    @Test("Default application support directory is app scoped")
    func defaultApplicationSupportDirectoryIsAppScoped() throws {
        let directory = try FileSessionStore.defaultApplicationSupportDirectory()

        #expect(directory.lastPathComponent == "Recorduck")
        #expect(directory.path.contains("Application Support"))
    }

    @Test("Canonical path validation rejects traversal, symlink escapes and foreign paths")
    func canonicalPathValidationRejectsEscapes() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 50, state: .queued)
        try await store.save(session)
        let sessionDirectory = store.sessionDirectory(for: session.id)

        let validSegment = sessionDirectory
            .appendingPathComponent("mic", isDirectory: true)
            .appendingPathComponent("segment-000001.caf")
        #expect(try store.validatedCanonicalStorageURL(validSegment) == validSegment)

        let traversalEscape = sessionDirectory
            .appendingPathComponent("..", isDirectory: true)
            .appendingPathComponent("..", isDirectory: true)
            .appendingPathComponent("escaped.caf")
        #expect(
            throws: FileSessionStoreError.pathEscapesSessionRoot(
                traversalEscape.standardizedFileURL
                    .resolvingSymlinksInPath()
                    .path
            )
        ) {
            _ = try store.validatedCanonicalStorageURL(traversalEscape)
        }

        let outsideDirectory = try temporaryDirectory()
            .appendingPathComponent("outside", isDirectory: true)
        try FileManager.default.createDirectory(
            at: outsideDirectory,
            withIntermediateDirectories: true
        )
        let symlink = sessionDirectory
            .appendingPathComponent("remote", isDirectory: true)
            .appendingPathComponent("outside-link", isDirectory: true)
        try FileManager.default.createSymbolicLink(
            at: symlink,
            withDestinationURL: outsideDirectory
        )
        let symlinkEscape = symlink.appendingPathComponent("segment.caf")
        #expect(
            throws: FileSessionStoreError.pathEscapesSessionRoot(
                outsideDirectory
                    .appendingPathComponent("segment.caf")
                    .standardizedFileURL
                    .path
            )
        ) {
            _ = try store.validatedCanonicalStorageURL(symlinkEscape)
        }

        let foreignPath = root
            .deletingLastPathComponent()
            .appendingPathComponent("foreign", isDirectory: true)
            .appendingPathComponent("session.json")
        #expect(
            throws: FileSessionStoreError.pathEscapesSessionRoot(
                foreignPath.standardizedFileURL
                    .resolvingSymlinksInPath()
                    .path
            )
        ) {
            _ = try store.validatedCanonicalStorageURL(foreignPath)
        }
    }

    @Test("Segments are discovered from canonical track directories in deterministic order")
    func discoversSegmentsFromTrackDirectories() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 60, state: .queued)
        try await store.save(session)
        let sessionDirectory = store.sessionDirectory(for: session.id)
        let micDirectory = sessionDirectory.appendingPathComponent(
            "mic",
            isDirectory: true
        )
        let remoteDirectory = sessionDirectory.appendingPathComponent(
            "remote",
            isDirectory: true
        )

        try Data("ignore".utf8).write(
            to: micDirectory.appendingPathComponent("notes.txt")
        )
        try Data().write(
            to: micDirectory.appendingPathComponent("segment-000002.caf")
        )
        try Data().write(
            to: micDirectory.appendingPathComponent("custom.caf")
        )
        try Data().write(
            to: micDirectory.appendingPathComponent("segment-000000.caf")
        )
        try Data().write(
            to: remoteDirectory.appendingPathComponent("segment-000001.caf")
        )

        let segments = try await store.segments(for: session)

        #expect(
            segments.map(\.track)
                == [.microphone, .microphone, .microphone, .remote]
        )
        #expect(segments.map(\.index) == [0, 0, 2, 1])
        #expect(
            segments.map { $0.url.lastPathComponent }
                == [
                    "custom.caf",
                    "segment-000000.caf",
                    "segment-000002.caf",
                    "segment-000001.caf",
                ]
        )
        #expect(
            segments.allSatisfy {
                $0.url.path.hasPrefix(
                    root.appendingPathComponent("Sessions").path + "/"
                )
            }
        )
    }

    @Test("Segment discovery rejects symlink escapes")
    func segmentDiscoveryRejectsSymlinkEscapes() async throws {
        let root = try temporaryDirectory()
        let store = FileSessionStore(applicationSupportDirectory: root)
        let session = fixtureSession(idSuffix: 61, state: .queued)
        try await store.save(session)
        let outside = try temporaryDirectory()
            .appendingPathComponent("outside-segment.caf")
        try Data("outside".utf8).write(to: outside)
        let symlink = store.sessionDirectory(for: session.id)
            .appendingPathComponent("mic", isDirectory: true)
            .appendingPathComponent("segment-000000.caf")
        try FileManager.default.createSymbolicLink(
            at: symlink,
            withDestinationURL: outside
        )

        await #expect(
            throws: FileSessionStoreError.pathEscapesSessionRoot(
                outside.standardizedFileURL.path
            )
        ) {
            _ = try await store.segments(for: session)
        }
    }

    private func fixtureSession(
        idSuffix: Int,
        state: RecordingState
    ) -> RecordingSession {
        RecordingSession(
            id: UUID(
                uuidString:
                    "00000000-0000-0000-0000-\(String(format: "%012d", idSuffix))"
            )!,
            state: state,
            startedAt: Date(timeIntervalSince1970: 1_788_300_000 + Double(idSuffix)),
            endedAt: Date(timeIntervalSince1970: 1_788_300_600 + Double(idSuffix)),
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

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "nagrywacz-file-session-store-\(UUID().uuidString)",
                isDirectory: true
            )
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        return directory
    }

    private func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

private struct ThrowingAtomicWriter: AtomicFileWriting {
    func write(_ data: Data, to url: URL) throws {
        throw TestStorageFailure.injected
    }
}

private enum TestStorageFailure: Error, Equatable {
    case injected
}
