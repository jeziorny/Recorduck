import NagrywaczCore

public enum StubHTTPClientError: Error, Sendable, Equatable {
    case noQueuedResult
    case injected(String)
}

public actor StubHTTPClient: HTTPClient {
    private var queuedResults: [Result<HTTPResponse, StubHTTPClientError>] = []
    private var requests: [HTTPRequest] = []

    public init() {}

    public var recordedRequests: [HTTPRequest] {
        requests
    }

    public func enqueue(_ response: HTTPResponse) {
        queuedResults.append(.success(response))
    }

    public func enqueue(error: StubHTTPClientError) {
        queuedResults.append(.failure(error))
    }

    public func send(_ request: HTTPRequest) throws -> HTTPResponse {
        requests.append(request)
        guard !queuedResults.isEmpty else {
            throw StubHTTPClientError.noQueuedResult
        }
        return try queuedResults.removeFirst().get()
    }
}
