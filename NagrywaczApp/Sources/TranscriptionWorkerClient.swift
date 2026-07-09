import Foundation
import Shared

final class TranscriptionWorkerClient {
    private var connection: NSXPCConnection?

    func ping(completion: @escaping (String?) -> Void) {
        let connection = NSXPCConnection(
            serviceName: TranscriptionWorkerConstants.serviceName
        )
        connection.remoteObjectInterface = NSXPCInterface(
            with: TranscriptionWorkerProtocol.self
        )
        connection.resume()
        self.connection = connection

        let proxy = connection.remoteObjectProxyWithErrorHandler { _ in
            completion(nil)
        }

        guard let worker = proxy as? TranscriptionWorkerProtocol else {
            connection.invalidate()
            self.connection = nil
            completion(nil)
            return
        }

        worker.ping { [weak self] response in
            connection.invalidate()
            self?.connection = nil
            completion(response)
        }
    }

    func process(
        _ request: WorkerTranscriptionRequest,
        completion: @escaping (Result<
            WorkerTranscriptionResponse,
            Error
        >) -> Void
    ) {
        let requestData: Data
        do {
            requestData = try WorkerMessageCodec.encode(request)
        } catch {
            completion(.failure(error))
            return
        }

        let connection = NSXPCConnection(
            serviceName: TranscriptionWorkerConstants.serviceName
        )
        connection.remoteObjectInterface = NSXPCInterface(
            with: TranscriptionWorkerProtocol.self
        )
        connection.resume()
        self.connection = connection

        let proxy = connection.remoteObjectProxyWithErrorHandler {
            [weak self] error in
            connection.invalidate()
            self?.connection = nil
            completion(.failure(error))
        }
        guard let worker = proxy as? TranscriptionWorkerProtocol else {
            connection.invalidate()
            self.connection = nil
            completion(.failure(TranscriptionWorkerClientError.invalidProxy))
            return
        }

        worker.process(requestData) { [weak self] responseData in
            connection.invalidate()
            self?.connection = nil
            do {
                completion(
                    .success(
                        try WorkerMessageCodec.decodeResponse(responseData)
                    )
                )
            } catch {
                completion(.failure(error))
            }
        }
    }
}

enum TranscriptionWorkerClientError: Error {
    case invalidProxy
}
