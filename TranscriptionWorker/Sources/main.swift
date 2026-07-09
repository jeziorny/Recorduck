import Darwin
import Foundation
import SpeakerKit
import Shared
import WhisperKit

private final class TranscriptionWorkerService:
    NSObject,
    TranscriptionWorkerProtocol,
    @unchecked Sendable
{
    func ping(reply: @escaping (String) -> Void) {
        reply("pong")
    }

    func process(
        _ requestData: Data,
        reply: @escaping (Data) -> Void
    ) {
        let replyBox = WorkerReply(reply)
        Task {
            let response = await Self.process(requestData)
            replyBox.send(Self.encode(response))
        }
    }

    private static func process(
        _ requestData: Data
    ) async -> WorkerTranscriptionResponse {
        let request: WorkerTranscriptionRequest
        do {
            request = try WorkerMessageCodec.decodeRequest(requestData)
        } catch let error as WorkerMessageCodecError {
            return .failure(
                WorkerTranscriptionFailure(
                    code: .unsupportedSchema,
                    message: String(describing: error)
                )
            )
        } catch {
            return .failure(
                WorkerTranscriptionFailure(
                    code: .malformedRequest,
                    message: "Request payload is malformed."
                )
            )
        }

        let modelURL = URL(
            fileURLWithPath: request.modelFolderPath,
            isDirectory: true
        )
        var isDirectory: ObjCBool = false
        guard
            FileManager.default.fileExists(
                atPath: modelURL.path,
                isDirectory: &isDirectory
            ),
            isDirectory.boolValue
        else {
            return .failure(
                WorkerTranscriptionFailure(
                    code: .modelUnavailable,
                    message: "Local model folder is unavailable."
                )
            )
        }

        let audioURL = URL(fileURLWithPath: request.audioFilePath)
        let tokenizerURL = URL(
            fileURLWithPath: request.tokenizerFolderPath,
            isDirectory: true
        )
        guard
            FileManager.default.fileExists(
                atPath: tokenizerURL
                    .appendingPathComponent("tokenizer.json")
                    .path
            )
        else {
            return .failure(
                WorkerTranscriptionFailure(
                    code: .tokenizerUnavailable,
                    message: "Local tokenizer folder is unavailable."
                )
            )
        }
        guard
            FileManager.default.fileExists(atPath: audioURL.path),
            !request.language.isEmpty
        else {
            return .failure(
                WorkerTranscriptionFailure(
                    code: .audioUnavailable,
                    message: "Local audio file or language is unavailable."
                )
            )
        }

        let startedAt = ContinuousClock.now
        let residentBytesBeforeLoad = currentResidentBytes()
        do {
            let rawResult = try await transcribe(
                request: request,
                modelURL: modelURL,
                tokenizerURL: tokenizerURL,
                audioURL: audioURL
            )
            await Task.yield()

            let duration = startedAt.duration(to: .now)
            return .success(
                WorkerTranscriptionResult(
                    requestID: request.requestID,
                    text: rawResult.text,
                    language: rawResult.language,
                    segments: rawResult.segments,
                    processingDurationSeconds:
                        duration.secondsAsDouble,
                    peakResidentBytes: peakResidentBytes(),
                    residentBytesBeforeLoad: residentBytesBeforeLoad,
                    residentBytesAfterUnload: currentResidentBytes()
                )
            )
        } catch {
            #if DEBUG
            let failureMessage =
                "Local transcription failed: \(String(reflecting: error))"
            #else
            let failureMessage = "Local transcription failed."
            #endif
            return .failure(
                WorkerTranscriptionFailure(
                    code: .transcriptionFailed,
                    message: failureMessage
                )
            )
        }
    }

    private static func transcribe(
        request: WorkerTranscriptionRequest,
        modelURL: URL,
        tokenizerURL: URL,
        audioURL: URL
    ) async throws -> WorkerRawTranscriptionResult {
        // Decode while the process is still light. On large models,
        // AVAudioFile can fail after Core ML has allocated its full working
        // set even though the same local file is readable before model load.
        let audioSamples = try AudioProcessor.loadAudioAsFloatArray(
            fromPath: audioURL.path
        )
        let whisperKit = try await WhisperKit(
                WhisperKitConfig(
                    modelFolder: modelURL.path,
                    tokenizerFolder: tokenizerURL,
                    verbose: false,
                    prewarm: true,
                    load: true,
                    download: false
                )
            )
        let options = DecodingOptions(
            verbose: false,
            task: .transcribe,
            language: request.language,
            skipSpecialTokens: true,
            wordTimestamps: true
        )
        let results: [TranscriptionResult]
        do {
            results = try await whisperKit.transcribe(
                audioArray: audioSamples,
                decodeOptions: options
            )
        } catch {
            await whisperKit.unloadModels()
            throw error
        }
        do {
            guard let result = results.first else {
                throw WorkerServiceError.missingResult
            }
            await whisperKit.unloadModels()
            return WorkerRawTranscriptionResult(
                text: result.text,
                language: result.language,
                segments: result.segments.map {
                    WorkerTranscriptionSegment(
                        startSeconds: Double($0.start),
                        endSeconds: Double($0.end),
                        text: $0.text
                    )
                }
            )
        } catch {
            await whisperKit.unloadModels()
            throw error
        }
    }

    private static func encode(
        _ response: WorkerTranscriptionResponse
    ) -> Data {
        if let data = try? WorkerMessageCodec.encode(response) {
            return data
        }
        let fallback = WorkerTranscriptionResponse.failure(
            WorkerTranscriptionFailure(
                code: .encodingFailed,
                message: "Worker response encoding failed."
            )
        )
        return (try? WorkerMessageCodec.encode(fallback)) ?? Data()
    }

    private static func peakResidentBytes() -> UInt64 {
        var usage = rusage()
        guard getrusage(RUSAGE_SELF, &usage) == 0 else {
            return 0
        }
        return UInt64(max(usage.ru_maxrss, 0))
    }

    private static func currentResidentBytes() -> UInt64 {
        var info = mach_task_basic_info()
        var count = mach_msg_type_number_t(
            MemoryLayout<mach_task_basic_info_data_t>.size
                / MemoryLayout<natural_t>.size
        )
        let result = withUnsafeMutablePointer(to: &info) {
            infoPointer in
            infoPointer.withMemoryRebound(
                to: integer_t.self,
                capacity: Int(count)
            ) {
                task_info(
                    mach_task_self_,
                    task_flavor_t(MACH_TASK_BASIC_INFO),
                    $0,
                    &count
                )
            }
        }
        guard result == KERN_SUCCESS else {
            return 0
        }
        return UInt64(info.resident_size)
    }
}

private enum WorkerServiceError: Error {
    case missingResult
}

private struct WorkerRawTranscriptionResult {
    let text: String
    let language: String
    let segments: [WorkerTranscriptionSegment]
}

private final class WorkerReply: @unchecked Sendable {
    private let reply: (Data) -> Void

    init(_ reply: @escaping (Data) -> Void) {
        self.reply = reply
    }

    func send(_ data: Data) {
        reply(data)
    }
}

private extension Duration {
    var secondsAsDouble: Double {
        let components = self.components
        return Double(components.seconds)
            + Double(components.attoseconds) / 1e18
    }
}

private final class TranscriptionWorkerListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(
        _ listener: NSXPCListener,
        shouldAcceptNewConnection newConnection: NSXPCConnection
    ) -> Bool {
        newConnection.exportedInterface = NSXPCInterface(
            with: TranscriptionWorkerProtocol.self
        )
        newConnection.exportedObject = TranscriptionWorkerService()
        newConnection.resume()
        return true
    }
}

private let delegate = TranscriptionWorkerListenerDelegate()
private let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
