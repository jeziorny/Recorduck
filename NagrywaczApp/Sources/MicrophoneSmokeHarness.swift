#if DEBUG
import AppKit
import Foundation
import NagrywaczAudio
import NagrywaczAudioHAL

@MainActor
final class MicrophoneSmokeHarness {
    private let resultURL: URL
    private let deviceID: String?
    private let durationSeconds: TimeInterval
    private var capture: AVAudioEngineMicrophoneCapture?

    static func fromEnvironment() -> MicrophoneSmokeHarness? {
        let environment = ProcessInfo.processInfo.environment
        guard
            let path = environment["NAGRYWACZ_MICROPHONE_SMOKE_RESULT"],
            !path.isEmpty
        else {
            return nil
        }

        let durationSeconds = TimeInterval(
            environment["NAGRYWACZ_MICROPHONE_SMOKE_DURATION_SECONDS"] ?? ""
        ) ?? 3
        let deviceID = environment["NAGRYWACZ_MICROPHONE_SMOKE_DEVICE_ID"]

        return MicrophoneSmokeHarness(
            resultURL: URL(fileURLWithPath: path),
            deviceID: deviceID?.isEmpty == true ? nil : deviceID,
            durationSeconds: max(0.25, durationSeconds)
        )
    }

    private init(
        resultURL: URL,
        deviceID: String?,
        durationSeconds: TimeInterval
    ) {
        self.resultURL = resultURL
        self.deviceID = deviceID
        self.durationSeconds = durationSeconds
    }

    func start() {
        Task { [weak self] in
            await self?.run()
        }
    }

    private func run() async {
        do {
            let ringBuffer = try SPSCAudioRingBuffer(
                slotCount: 128,
                bytesPerSlot: 65_536
            )
            let capture = AVAudioEngineMicrophoneCapture()
            self.capture = capture

            try await capture.start(
                deviceID: deviceID,
                ringBuffer: ringBuffer
            )

            let deadline = Date().addingTimeInterval(durationSeconds)
            var firstPacket: SPSCAudioPacketMetadata?
            var firstByteCount: Int?
            var scratch = [UInt8](
                repeating: 0,
                count: ringBuffer.bytesPerSlot
            )
            var readError: String?

            repeat {
                while true {
                    let readResult = scratch.withUnsafeMutableBytes {
                        ringBuffer.read(
                            into: $0.baseAddress,
                            capacity: $0.count
                        )
                    }

                    switch readResult {
                    case let .packet(metadata, byteCount):
                        if firstPacket == nil {
                            firstPacket = metadata
                            firstByteCount = byteCount
                        }
                    case .empty:
                        break
                    case let .destinationTooSmall(requiredByteCount):
                        readError =
                            "microphone packet exceeded smoke buffer: \(requiredByteCount) bytes"
                    case .invalidDestination:
                        readError = "microphone smoke read buffer is invalid"
                    }

                    if readResult == .empty || readError != nil {
                        break
                    }
                }

                if firstPacket != nil || readError != nil {
                    break
                }

                try? await Task.sleep(nanoseconds: 50_000_000)
            } while Date() < deadline

            await capture.stop()
            self.capture = nil

            let result = AudioCaptureSmokeResult.microphone(
                packet: readError == nil ? firstPacket : nil,
                byteCount: readError == nil ? firstByteCount : nil,
                metrics: ringBuffer.metrics,
                error: readError
                    ?? (firstPacket == nil
                        ? "microphone did not deliver buffers in time"
                        : nil)
            )
            write(result: result)
        } catch {
            write(
                result: AudioCaptureSmokeResult.microphone(
                    packet: nil,
                    byteCount: nil,
                    metrics: SPSCAudioRingBufferMetrics(
                        writtenBufferCount: 0,
                        readBufferCount: 0,
                        droppedBufferCount: 0,
                        underrunCount: 0,
                        maximumFillCount: 0,
                        currentFillCount: 0
                    ),
                    error: String(describing: error)
                )
            )
        }

        NSApplication.shared.terminate(nil)
    }

    private func write(result: AudioCaptureSmokeResult) {
        do {
            try FileManager.default.createDirectory(
                at: resultURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(result)
            try data.write(to: resultURL, options: .atomic)
        } catch {
            NSLog("Microphone smoke result write failed: \(error)")
        }
    }
}
#endif
