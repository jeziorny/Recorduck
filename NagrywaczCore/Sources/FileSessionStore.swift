import Darwin
import Foundation

public actor FileSessionStore:
    SessionStoring,
    RecordingSegmentCataloging
{
    private let applicationSupportDirectory: URL
    private let sessionsDirectory: URL
    private let atomicWriter: any AtomicFileWriting
    private let fileManager: FileManager

    public init(
        applicationSupportDirectory: URL,
        atomicWriter: any AtomicFileWriting = POSIXAtomicFileWriter(),
        fileManager: FileManager = .default
    ) {
        let standardizedRoot = applicationSupportDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()
        self.applicationSupportDirectory = standardizedRoot
        sessionsDirectory = standardizedRoot
            .appendingPathComponent("Sessions", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
        self.atomicWriter = atomicWriter
        self.fileManager = fileManager
    }

    public init(
        sessionsDirectory: URL,
        atomicWriter: any AtomicFileWriting = POSIXAtomicFileWriter(),
        fileManager: FileManager = .default
    ) {
        let standardizedSessionsDirectory = sessionsDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()
        applicationSupportDirectory = standardizedSessionsDirectory
            .deletingLastPathComponent()
        self.sessionsDirectory = standardizedSessionsDirectory
        self.atomicWriter = atomicWriter
        self.fileManager = fileManager
    }

    public nonisolated func sessionDirectory(for id: UUID) -> URL {
        sessionsDirectory
            .appendingPathComponent(id.uuidString, isDirectory: true)
            .standardizedFileURL
    }

    public nonisolated func validatedCanonicalStorageURL(
        _ url: URL
    ) throws -> URL {
        let standardized = Self.canonicalStorageURL(for: url)
        let rootPath = sessionsDirectory.path
        let path = standardized.path
        guard path == rootPath || path.hasPrefix(rootPath + "/") else {
            throw FileSessionStoreError.pathEscapesSessionRoot(path)
        }
        return standardized
    }

    public static func defaultApplicationSupportDirectory(
        fileManager: FileManager = .default
    ) throws -> URL {
        let base = try fileManager.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        )
        return base.appendingPathComponent("Recorduck", isDirectory: true)
    }

    public func save(_ session: RecordingSession) async throws {
        let directory = sessionDirectory(for: session.id)
        try validate(directory)
        try createLayout(at: directory)
        let data = try JSONEncoder.sessionManifest.encode(session)
        try atomicWriter.write(data, to: manifestURL(for: session.id))
    }

    public func load(id: UUID) async throws -> RecordingSession {
        let manifestURL = manifestURL(for: id)
        try validate(manifestURL)
        guard fileManager.fileExists(atPath: manifestURL.path) else {
            throw FileSessionStoreError.missingSession(id)
        }
        let data = try Data(contentsOf: manifestURL)
        return try decodeSessionManifest(data)
    }

    public func append(
        _ event: SessionJournalEvent,
        to sessionID: UUID
    ) async throws {
        let directory = sessionDirectory(for: sessionID)
        try validate(directory)
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        let journalURL = journalURL(for: sessionID)
        try ensureJournalExists(at: journalURL)

        let sanitized = event.sanitizedForPersistentJournal()
        var line = try JSONEncoder.sessionJournal.encode(sanitized)
        line.append(UInt8(ascii: "\n"))

        let handle = try FileHandle(forWritingTo: journalURL)
        defer {
            try? handle.close()
        }
        try handle.seekToEnd()
        try handle.write(contentsOf: line)
        try handle.synchronize()
    }

    public func events(for sessionID: UUID) async throws -> [SessionJournalEvent] {
        let journalURL = journalURL(for: sessionID)
        try validate(journalURL)
        guard fileManager.fileExists(atPath: journalURL.path) else {
            return []
        }
        let data = try Data(contentsOf: journalURL)
        guard !data.isEmpty else {
            return []
        }
        let raw = String(decoding: data, as: UTF8.self)
        return try raw
            .split(separator: "\n", omittingEmptySubsequences: true)
            .map { line in
                guard let lineData = String(line).data(using: .utf8) else {
                    throw FileSessionStoreError.corruptJournal
                }
                do {
                    return try JSONDecoder.sessionJournal.decode(
                        SessionJournalEvent.self,
                        from: lineData
                    )
                } catch {
                    throw FileSessionStoreError.corruptJournal
                }
            }
    }

    public func recoverableSessions() async throws -> [RecordingSession] {
        guard fileManager.fileExists(atPath: sessionsDirectory.path) else {
            return []
        }
        let children = try fileManager.contentsOfDirectory(
            at: sessionsDirectory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        )
        let sessions = children.compactMap { child -> RecordingSession? in
            guard UUID(uuidString: child.lastPathComponent) != nil else {
                return nil
            }
            let manifestURL = child.appendingPathComponent("session.json")
            guard let data = try? Data(contentsOf: manifestURL) else {
                return nil
            }
            return try? decodeSessionManifest(data)
        }
        return sessions
            .filter { $0.state != .idle }
            .sorted { lhs, rhs in
                if lhs.startedAt == rhs.startedAt {
                    return lhs.id.uuidString < rhs.id.uuidString
                }
                return lhs.startedAt < rhs.startedAt
            }
    }

    public func segments(
        for session: RecordingSession
    ) async throws -> [RecordingSegment] {
        let directory = sessionDirectory(for: session.id)
        try validate(directory)
        var segments: [RecordingSegment] = []
        for track in session.tracks {
            let trackDirectory = directory.appendingPathComponent(
                track.directoryName,
                isDirectory: true
            )
            try validate(trackDirectory)
            guard fileManager.fileExists(atPath: trackDirectory.path) else {
                continue
            }
            let children = try fileManager.contentsOfDirectory(
                at: trackDirectory,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            )
            let cafURLs = children
                .filter { $0.pathExtension == "caf" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
            for (fallbackIndex, url) in cafURLs.enumerated() {
                let canonicalURL = try validatedCanonicalStorageURL(url)
                segments.append(
                    RecordingSegment(
                        track: track.kind,
                        index: Self.segmentIndex(
                            from: url.lastPathComponent
                        ) ?? fallbackIndex,
                        url: canonicalURL
                    )
                )
            }
        }
        return segments.sorted { lhs, rhs in
            if lhs.track != rhs.track {
                return lhs.track.rawValue < rhs.track.rawValue
            }
            if lhs.index != rhs.index {
                return lhs.index < rhs.index
            }
            return lhs.url.path < rhs.url.path
        }
    }

    private func createLayout(at directory: URL) throws {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: directory.appendingPathComponent("mic", isDirectory: true),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: directory.appendingPathComponent("remote", isDirectory: true),
            withIntermediateDirectories: true
        )
        try ensureJournalExists(
            at: directory.appendingPathComponent("journal.ndjson")
        )
    }

    private func ensureJournalExists(at url: URL) throws {
        if !fileManager.fileExists(atPath: url.path) {
            _ = fileManager.createFile(
                atPath: url.path,
                contents: Data()
            )
        }
    }

    private func manifestURL(for id: UUID) -> URL {
        sessionDirectory(for: id).appendingPathComponent("session.json")
    }

    private func journalURL(for id: UUID) -> URL {
        sessionDirectory(for: id).appendingPathComponent("journal.ndjson")
    }

    private func decodeSessionManifest(
        _ data: Data
    ) throws -> RecordingSession {
        let header: SessionManifestHeader
        do {
            header = try JSONDecoder.sessionManifest.decode(
                SessionManifestHeader.self,
                from: data
            )
        } catch {
            throw FileSessionStoreError.corruptManifest
        }
        guard header.schemaVersion == RecordingSession.currentSchemaVersion else {
            throw FileSessionStoreError.unsupportedSchemaVersion(
                header.schemaVersion
            )
        }
        do {
            return try JSONDecoder.sessionManifest.decode(
                RecordingSession.self,
                from: data
            )
        } catch {
            throw FileSessionStoreError.corruptManifest
        }
    }

    private func validate(_ url: URL) throws {
        _ = try validatedCanonicalStorageURL(url)
    }

    private nonisolated static func canonicalStorageURL(for url: URL) -> URL {
        var existingAncestor = url.standardizedFileURL
        var missingComponents: [String] = []
        while !FileManager.default.fileExists(atPath: existingAncestor.path) {
            let parent = existingAncestor.deletingLastPathComponent()
            if parent.path == existingAncestor.path {
                break
            }
            missingComponents.insert(existingAncestor.lastPathComponent, at: 0)
            existingAncestor = parent
        }

        let resolvedAncestor = existingAncestor
            .standardizedFileURL
            .resolvingSymlinksInPath()
        return missingComponents.reduce(resolvedAncestor) { partialURL, component in
            partialURL.appendingPathComponent(component)
        }.standardizedFileURL
    }

    private nonisolated static func segmentIndex(from filename: String) -> Int? {
        guard
            filename.hasPrefix("segment-"),
            filename.hasSuffix(".caf")
        else {
            return nil
        }
        let start = filename.index(
            filename.startIndex,
            offsetBy: "segment-".count
        )
        let end = filename.index(
            filename.endIndex,
            offsetBy: -".caf".count
        )
        return Int(filename[start..<end])
    }
}

public enum FileSessionStoreError:
    Error,
    Sendable,
    Equatable
{
    case missingSession(UUID)
    case unsupportedSchemaVersion(Int)
    case corruptManifest
    case corruptJournal
    case pathEscapesSessionRoot(String)
    case atomicWriteFailed(String)
}

public protocol AtomicFileWriting: Sendable {
    func write(_ data: Data, to url: URL) throws
}

public struct POSIXAtomicFileWriter: AtomicFileWriting {
    public init() {}

    public func write(_ data: Data, to url: URL) throws {
        let directory = url.deletingLastPathComponent()
        let temporaryURL = directory.appendingPathComponent(
            ".\(url.lastPathComponent).\(UUID().uuidString).partial"
        )
        let temporaryPath = temporaryURL.path
        let destinationPath = url.path
        let descriptor = open(
            temporaryPath,
            O_CREAT | O_TRUNC | O_WRONLY | O_CLOEXEC,
            S_IRUSR | S_IWUSR
        )
        guard descriptor >= 0 else {
            throw FileSessionStoreError.atomicWriteFailed(
                "open failed: \(errno)"
            )
        }
        var shouldRemoveTemporaryFile = true
        var descriptorIsOpen = true
        do {
            try data.withUnsafeBytes { bytes in
                var remaining = bytes.count
                var offset = 0
                while remaining > 0 {
                    let written = Darwin.write(
                        descriptor,
                        bytes.baseAddress!.advanced(by: offset),
                        remaining
                    )
                    guard written >= 0 else {
                        throw FileSessionStoreError.atomicWriteFailed(
                            "write failed: \(errno)"
                        )
                    }
                    remaining -= written
                    offset += written
                }
            }
            guard fsync(descriptor) == 0 else {
                throw FileSessionStoreError.atomicWriteFailed(
                    "fsync failed: \(errno)"
                )
            }
            guard close(descriptor) == 0 else {
                throw FileSessionStoreError.atomicWriteFailed(
                    "close failed: \(errno)"
                )
            }
            descriptorIsOpen = false
            guard rename(temporaryPath, destinationPath) == 0 else {
                throw FileSessionStoreError.atomicWriteFailed(
                    "rename failed: \(errno)"
                )
            }
            shouldRemoveTemporaryFile = false
            try syncDirectory(directory)
        } catch {
            if descriptorIsOpen {
                _ = close(descriptor)
            }
            if shouldRemoveTemporaryFile {
                try? FileManager.default.removeItem(at: temporaryURL)
            }
            throw error
        }
    }

    private func syncDirectory(_ directory: URL) throws {
        let descriptor = open(directory.path, O_RDONLY | O_CLOEXEC)
        guard descriptor >= 0 else {
            throw FileSessionStoreError.atomicWriteFailed(
                "open directory failed: \(errno)"
            )
        }
        defer {
            _ = close(descriptor)
        }
        guard fsync(descriptor) == 0 else {
            throw FileSessionStoreError.atomicWriteFailed(
                "fsync directory failed: \(errno)"
            )
        }
    }
}

private struct SessionManifestHeader: Decodable {
    let schemaVersion: Int
}

public extension JSONEncoder {
    static var sessionManifest: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }

    static var sessionJournal: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }
}

public extension JSONDecoder {
    static var sessionManifest: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    static var sessionJournal: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}

private extension SessionJournalEvent {
    func sanitizedForPersistentJournal() -> SessionJournalEvent {
        SessionJournalEvent(
            timestamp: timestamp,
            kind: kind,
            message: ""
        )
    }
}
