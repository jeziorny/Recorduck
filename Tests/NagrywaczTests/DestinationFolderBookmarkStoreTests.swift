import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Destination folder bookmark store")
struct DestinationFolderBookmarkStoreTests {
    @Test("Missing bookmark resolves to nil")
    func missingBookmarkResolvesToNil() async throws {
        let root = try temporaryDirectory()
        let store = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )

        #expect(try await store.resolve() == nil)
    }

    @Test("Saved folder bookmark survives a new store instance")
    func savedFolderBookmarkSurvivesNewStoreInstance() async throws {
        let root = try temporaryDirectory()
        let folder = try temporaryDirectory()
            .appendingPathComponent("Nagrania", isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )

        let firstStore = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )
        try await firstStore.save(folderURL: folder)

        let secondStore = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )
        let resolved = try await secondStore.resolve()

        #expect(
            resolved?.url
                == folder.standardizedFileURL.resolvingSymlinksInPath()
        )
        #expect(resolved?.isStale == false)
        #expect(
            fileExists(
                root
                    .appendingPathComponent("Preferences", isDirectory: true)
                    .appendingPathComponent("destination-folder.bookmark")
            )
        )
    }

    @Test("Saving a new folder replaces the previous bookmark")
    func savingNewFolderReplacesPreviousBookmark() async throws {
        let root = try temporaryDirectory()
        let firstFolder = try makeFolder(named: "first")
        let secondFolder = try makeFolder(named: "second")
        let store = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )

        try await store.save(folderURL: firstFolder)
        try await store.save(folderURL: secondFolder)

        #expect(
            try await store.resolve()?.url
                == secondFolder.standardizedFileURL.resolvingSymlinksInPath()
        )
    }

    @Test("Save rejects missing paths and regular files")
    func saveRejectsMissingPathsAndRegularFiles() async throws {
        let root = try temporaryDirectory()
        let store = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )
        let missing = root.appendingPathComponent(
            "missing-output-folder",
            isDirectory: true
        )
        let file = root.appendingPathComponent("not-a-folder.txt")
        try Data("not a folder".utf8).write(to: file)

        await #expect(
            throws: DestinationFolderBookmarkStoreError.folderDoesNotExist(
                missing.standardizedFileURL.path
            )
        ) {
            try await store.save(folderURL: missing)
        }
        await #expect(
            throws: DestinationFolderBookmarkStoreError.notAFolder(
                file.standardizedFileURL.resolvingSymlinksInPath().path
            )
        ) {
            try await store.save(folderURL: file)
        }
    }

    @Test("Corrupt bookmark file produces a controlled error")
    func corruptBookmarkProducesControlledError() async throws {
        let root = try temporaryDirectory()
        let store = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )
        let bookmarkURL = root
            .appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("destination-folder.bookmark")
        try FileManager.default.createDirectory(
            at: bookmarkURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data("not-a-bookmark".utf8).write(to: bookmarkURL)

        await #expect(
            throws: DestinationFolderBookmarkStoreError.corruptBookmark
        ) {
            _ = try await store.resolve()
        }
    }

    @Test("Clearing removes persisted bookmark")
    func clearingRemovesPersistedBookmark() async throws {
        let root = try temporaryDirectory()
        let folder = try makeFolder(named: "clear-me")
        let store = DestinationFolderBookmarkStore(
            applicationSupportDirectory: root
        )

        try await store.save(folderURL: folder)
        try await store.clear()

        #expect(try await store.resolve() == nil)
    }

    private func makeFolder(named name: String) throws -> URL {
        let folder = try temporaryDirectory()
            .appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(
            at: folder,
            withIntermediateDirectories: true
        )
        return folder
    }

    private func temporaryDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(
                "nagrywacz-destination-bookmark-\(UUID().uuidString)",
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
