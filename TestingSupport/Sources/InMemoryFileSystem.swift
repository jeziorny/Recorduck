import Foundation
import NagrywaczCore

public enum TestFileSystemOperation: String, Sendable, Equatable {
    case write
    case read
    case remove
}

public enum TestFileSystemError: Error, Sendable, Equatable {
    case injected(TestFileSystemOperation)
    case fileNotFound(String)
}

public actor InMemoryFileSystem: FileSystem {
    private var files: [String: Data]
    private var nextFailure: TestFileSystemOperation?

    public init(files: [URL: Data] = [:]) {
        self.files = Dictionary(
            uniqueKeysWithValues: files.map {
                ($0.key.standardizedFileURL.path, $0.value)
            }
        )
    }

    public func failNext(_ operation: TestFileSystemOperation) {
        nextFailure = operation
    }

    public func write(_ data: Data, to url: URL) throws {
        try throwInjectedFailureIfNeeded(for: .write)
        files[key(for: url)] = data
    }

    public func read(from url: URL) throws -> Data {
        try throwInjectedFailureIfNeeded(for: .read)
        let path = key(for: url)
        guard let data = files[path] else {
            throw TestFileSystemError.fileNotFound(path)
        }
        return data
    }

    public func remove(at url: URL) throws {
        try throwInjectedFailureIfNeeded(for: .remove)
        let path = key(for: url)
        guard files.removeValue(forKey: path) != nil else {
            throw TestFileSystemError.fileNotFound(path)
        }
    }

    public func fileExists(at url: URL) -> Bool {
        files[key(for: url)] != nil
    }

    private func throwInjectedFailureIfNeeded(
        for operation: TestFileSystemOperation
    ) throws {
        guard nextFailure == operation else {
            return
        }
        nextFailure = nil
        throw TestFileSystemError.injected(operation)
    }

    private func key(for url: URL) -> String {
        url.standardizedFileURL.path
    }
}
