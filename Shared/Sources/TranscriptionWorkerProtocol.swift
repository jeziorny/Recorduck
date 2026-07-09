import Foundation

@objc(TranscriptionWorkerProtocol)
public protocol TranscriptionWorkerProtocol: AnyObject {
    func ping(reply: @escaping (String) -> Void)
    func process(
        _ request: Data,
        reply: @escaping (Data) -> Void
    )
}

public enum TranscriptionWorkerConstants {
    public static let serviceName = "pl.jakubjeziorny.Recorduck.TranscriptionWorker"
}
