import Foundation

public actor DestinationFolderBookmarkStore {
    private let preferencesDirectory: URL
    private let bookmarkURL: URL
    private let atomicWriter: any AtomicFileWriting
    private let fileManager: FileManager

    public init(
        applicationSupportDirectory: URL,
        atomicWriter: any AtomicFileWriting = POSIXAtomicFileWriter(),
        fileManager: FileManager = .default
    ) {
        let root = applicationSupportDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()
        preferencesDirectory = root.appendingPathComponent(
            "Preferences",
            isDirectory: true
        )
        bookmarkURL = preferencesDirectory
            .appendingPathComponent("destination-folder.bookmark")
        self.atomicWriter = atomicWriter
        self.fileManager = fileManager
    }

    public func save(folderURL: URL) async throws {
        let folderURL = try canonicalExistingFolderURL(folderURL)
        try fileManager.createDirectory(
            at: preferencesDirectory,
            withIntermediateDirectories: true
        )
        let data = try folderURL.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        try atomicWriter.write(data, to: bookmarkURL)
    }

    public func resolve() async throws -> DestinationFolderBookmark? {
        guard fileManager.fileExists(atPath: bookmarkURL.path) else {
            return nil
        }
        let data = try Data(contentsOf: bookmarkURL)
        var isStale = false
        do {
            let resolvedURL = try URL(
                resolvingBookmarkData: data,
                options: [.withSecurityScope],
                relativeTo: nil,
                bookmarkDataIsStale: &isStale
            )
            return DestinationFolderBookmark(
                url: resolvedURL
                    .standardizedFileURL
                    .resolvingSymlinksInPath(),
                isStale: isStale
            )
        } catch {
            throw DestinationFolderBookmarkStoreError.corruptBookmark
        }
    }

    public func clear() async throws {
        guard fileManager.fileExists(atPath: bookmarkURL.path) else {
            return
        }
        try fileManager.removeItem(at: bookmarkURL)
    }

    private func canonicalExistingFolderURL(_ url: URL) throws -> URL {
        let canonical = url
            .standardizedFileURL
            .resolvingSymlinksInPath()
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(
            atPath: canonical.path,
            isDirectory: &isDirectory
        ) else {
            throw DestinationFolderBookmarkStoreError.folderDoesNotExist(
                canonical.path
            )
        }
        guard isDirectory.boolValue else {
            throw DestinationFolderBookmarkStoreError.notAFolder(
                canonical.path
            )
        }
        return canonical
    }
}

public struct DestinationFolderBookmark:
    Sendable,
    Equatable
{
    public let url: URL
    public let isStale: Bool

    public init(
        url: URL,
        isStale: Bool
    ) {
        self.url = url
        self.isStale = isStale
    }
}

public enum DestinationFolderBookmarkStoreError:
    Error,
    Sendable,
    Equatable,
    CustomStringConvertible
{
    case folderDoesNotExist(String)
    case notAFolder(String)
    case corruptBookmark

    public var description: String {
        switch self {
        case let .folderDoesNotExist(path):
            return "Folder nie istnieje: \(path)"
        case let .notAFolder(path):
            return "To nie jest folder: \(path)"
        case .corruptBookmark:
            return "Nie mogę odczytać zapisanego folderu. Wybierz go ponownie."
        }
    }
}
