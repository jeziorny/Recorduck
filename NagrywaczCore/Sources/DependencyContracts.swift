import Foundation

public protocol WallClock: Sendable {
    func now() async -> Date
}

public protocol UUIDGenerating: Sendable {
    func next() async -> UUID
}

public protocol FileSystem: Sendable {
    func write(_ data: Data, to url: URL) async throws
    func read(from url: URL) async throws -> Data
    func remove(at url: URL) async throws
    func fileExists(at url: URL) async -> Bool
}

public struct HTTPRequest: Sendable, Equatable {
    public let url: URL
    public let method: String
    public let headers: [String: String]
    public let body: Data?

    public init(
        url: URL,
        method: String = "GET",
        headers: [String: String] = [:],
        body: Data? = nil
    ) {
        self.url = url
        self.method = method
        self.headers = headers
        self.body = body
    }
}

public struct HTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let headers: [String: String]
    public let body: Data

    public init(
        statusCode: Int,
        headers: [String: String] = [:],
        body: Data
    ) {
        self.statusCode = statusCode
        self.headers = headers
        self.body = body
    }
}

public protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
}

public enum CapturePermission: String, Sendable, Hashable, CaseIterable {
    case microphone
    case systemAudio
}

public enum AuthorizationStatus: String, Sendable, Equatable {
    case notDetermined
    case denied
    case restricted
    case authorized
}

public protocol PermissionAuthorizing: Sendable {
    func status(for permission: CapturePermission) async -> AuthorizationStatus
    func request(_ permission: CapturePermission) async -> AuthorizationStatus
}
