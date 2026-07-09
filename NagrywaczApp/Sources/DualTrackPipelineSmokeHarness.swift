#if DEBUG
import AppKit
import CoreAudio
import Darwin
import Foundation
import NagrywaczAudio
import NagrywaczAudioHAL

@MainActor
final class DualTrackPipelineSmokeHarness: @unchecked Sendable {
    private let resultURL: URL
    private let outputDirectory: URL
    private let durationSeconds: TimeInterval
    private let microphoneDeviceID: String?

    private let processTapCapture = PrivateProcessTapCapture()
    private var microphoneCapture: AVAudioEngineMicrophoneCapture?
    private var player: Process?

    static func fromEnvironment() -> DualTrackPipelineSmokeHarness? {
        let environment = ProcessInfo.processInfo.environment
        guard
            let path = environment["NAGRYWACZ_DUAL_TRACK_SMOKE_RESULT"],
            !path.isEmpty
        else {
            return nil
        }
        let resultURL = URL(fileURLWithPath: path)
        let outputDirectory = environment["NAGRYWACZ_DUAL_TRACK_SMOKE_OUTPUT_DIR"]
            .flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
            ?? resultURL
                .deletingLastPathComponent()
                .appendingPathComponent("dual-track-smoke", isDirectory: true)
        let durationSeconds = TimeInterval(
            environment["NAGRYWACZ_DUAL_TRACK_SMOKE_DURATION_SECONDS"] ?? ""
        ) ?? 3
        let microphoneDeviceID =
            environment["NAGRYWACZ_DUAL_TRACK_SMOKE_MICROPHONE_DEVICE_ID"]

        return DualTrackPipelineSmokeHarness(
            resultURL: resultURL,
            outputDirectory: outputDirectory,
            durationSeconds: max(0.5, durationSeconds),
            microphoneDeviceID:
                microphoneDeviceID?.isEmpty == true ? nil : microphoneDeviceID
        )
    }

    private init(
        resultURL: URL,
        outputDirectory: URL,
        durationSeconds: TimeInterval,
        microphoneDeviceID: String?
    ) {
        self.resultURL = resultURL
        self.outputDirectory = outputDirectory
        self.durationSeconds = durationSeconds
        self.microphoneDeviceID = microphoneDeviceID
    }

    func start() {
        Task { [weak self] in
            await self?.run()
        }
    }

    private func run() async {
        var microphoneCapture: AVAudioEngineMicrophoneCapture?
        var microphoneRing: SPSCAudioRingBuffer?
        var remoteRing: SPSCAudioRingBuffer?
        do {
            try FileManager.default.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true
            )
            try? FileManager.default.removeItem(at: outputDirectory)
            try FileManager.default.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true
            )

            let originHostTime = mach_absolute_time()
            let timeline = try MonotonicAudioTimeline(
                originHostTime: originHostTime,
                ticksPerSecond: try hostTicksPerSecond()
            )
            let pipeline = try DualTrackAudioPipeline(
                rootDirectory: outputDirectory,
                timeline: timeline
            )
            let createdMicrophoneRing = try SPSCAudioRingBuffer(
                slotCount: 256,
                bytesPerSlot: 1_048_576
            )
            let createdRemoteRing = try SPSCAudioRingBuffer(
                slotCount: 256,
                bytesPerSlot: 1_048_576
            )
            microphoneRing = createdMicrophoneRing
            remoteRing = createdRemoteRing

            let createdMicrophoneCapture = AVAudioEngineMicrophoneCapture()
            microphoneCapture = createdMicrophoneCapture
            self.microphoneCapture = createdMicrophoneCapture
            try await createdMicrophoneCapture.start(
                deviceID: microphoneDeviceID,
                ringBuffer: createdMicrophoneRing
            )

            let player = try startAudioPlayer()
            self.player = player
            let processObjectID = try await waitForProcessObjectID(
                pid: player.processIdentifier
            )

            let remoteWriterBox = ProcessTapWriterBox()
            try processTapCapture.start(processObjectIDs: [processObjectID]) {
                inputTime,
                inputData in
                remoteWriterBox.write(
                    inputTime: inputTime,
                    inputData: inputData
                )
            }
            guard
                case let .running(_, aggregateDeviceID) =
                    processTapCapture.state
            else {
                throw DualTrackPipelineSmokeHarnessError
                    .processTapDidNotStart
            }
            let streamFormat = try readStreamFormat(
                deviceID: aggregateDeviceID
            )
            remoteWriterBox.set(
                ProcessTapRingBufferWriter(
                    ringBuffer: createdRemoteRing,
                    streamFormat: streamFormat
                )
            )

            let deadline = Date().addingTimeInterval(durationSeconds)
            var microphonePackets = 0
            var remotePackets = 0
            var latestSummary = DualTrackAudioPipelineDrainSummary(
                microphonePackets: 0,
                remotePackets: 0,
                microphoneMetrics: createdMicrophoneRing.metrics,
                remoteMetrics: createdRemoteRing.metrics
            )
            while Date() < deadline {
                let summary = try await pipeline.drain(
                    microphone: createdMicrophoneRing,
                    remote: createdRemoteRing
                )
                microphonePackets += summary.microphonePackets
                remotePackets += summary.remotePackets
                latestSummary = summary
                try? await Task.sleep(nanoseconds: 50_000_000)
            }

            try processTapCapture.stop()
            await createdMicrophoneCapture.stop()
            self.microphoneCapture = nil
            if player.isRunning {
                player.terminate()
            }

            let finalSummary = try await pipeline.drain(
                microphone: createdMicrophoneRing,
                remote: createdRemoteRing
            )
            microphonePackets += finalSummary.microphonePackets
            remotePackets += finalSummary.remotePackets
            latestSummary = DualTrackAudioPipelineDrainSummary(
                microphonePackets: microphonePackets,
                remotePackets: remotePackets,
                microphoneMetrics: finalSummary.microphoneMetrics,
                remoteMetrics: finalSummary.remoteMetrics
            )
            let segments = try await pipeline.finalize()
            write(
                result: DualTrackPipelineSmokeResult.make(
                    durationSeconds: durationSeconds,
                    segments: segments,
                    drainSummary: latestSummary
                )
            )
        } catch {
            try? processTapCapture.stop()
            if let microphoneCapture {
                await microphoneCapture.stop()
            }
            self.microphoneCapture = nil
            if player?.isRunning == true {
                player?.terminate()
            }
            if let microphoneRing, let remoteRing {
                write(
                    result: DualTrackPipelineSmokeResult.make(
                        durationSeconds: durationSeconds,
                        segments: DualTrackCAFSegments(
                            microphone: [],
                            remote: []
                        ),
                        drainSummary: DualTrackAudioPipelineDrainSummary(
                            microphonePackets: 0,
                            remotePackets: 0,
                            microphoneMetrics: microphoneRing.metrics,
                            remoteMetrics: remoteRing.metrics
                        ),
                        error: String(describing: error)
                    )
                )
            } else {
                write(
                    result: DualTrackPipelineSmokeResult.failure(
                        durationSeconds: durationSeconds,
                        error: String(describing: error)
                    )
                )
            }
        }

        NSApplication.shared.terminate(nil)
    }

    private func startAudioPlayer() throws -> Process {
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [
            "--volume", "0.02",
            "--rate", "0.1",
            "/System/Library/Sounds/Funk.aiff",
        ]
        try player.run()
        return player
    }

    private func waitForProcessObjectID(
        pid: Int32
    ) async throws -> AudioObjectID {
        let deadline = Date().addingTimeInterval(8)
        let enumerator = AudioHardwareProcessEnumerator()
        repeat {
            if
                let process = try enumerator.processes().first(
                    where: { $0.pid == pid }
                )
            {
                return process.objectID
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        } while Date() < deadline
        throw DualTrackPipelineSmokeHarnessError.processDidNotAppear(pid)
    }

    private func readStreamFormat(
        deviceID: AudioObjectID
    ) throws -> AudioStreamBasicDescription {
        for scope in [
            kAudioObjectPropertyScopeInput,
            kAudioObjectPropertyScopeOutput,
            kAudioObjectPropertyScopeGlobal,
        ] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamFormat,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain
            )
            var format = AudioStreamBasicDescription()
            var dataSize = UInt32(
                MemoryLayout<AudioStreamBasicDescription>.size
            )
            let status = AudioObjectGetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                &dataSize,
                &format
            )
            if
                status == noErr,
                format.mSampleRate > 0,
                format.mBytesPerFrame > 0,
                format.mChannelsPerFrame > 0
            {
                return format
            }
        }
        throw DualTrackPipelineSmokeHarnessError.streamFormatUnavailable
    }

    private func hostTicksPerSecond() throws -> Double {
        var info = mach_timebase_info_data_t()
        let status = mach_timebase_info(&info)
        guard status == KERN_SUCCESS, info.numer > 0, info.denom > 0 else {
            throw DualTrackPipelineSmokeHarnessError.hostClockUnavailable
        }
        let nanosecondsPerTick = Double(info.numer) / Double(info.denom)
        return 1_000_000_000 / nanosecondsPerTick
    }

    private func write(result: DualTrackPipelineSmokeResult) {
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
            NSLog("Dual-track smoke result write failed: \(error)")
        }
    }
}

private enum DualTrackPipelineSmokeHarnessError:
    Error,
    Sendable,
    CustomStringConvertible
{
    case processDidNotAppear(Int32)
    case processTapDidNotStart
    case streamFormatUnavailable
    case hostClockUnavailable

    var description: String {
        switch self {
        case let .processDidNotAppear(pid):
            return "process did not appear in Core Audio: \(pid)"
        case .processTapDidNotStart:
            return "process tap did not start"
        case .streamFormatUnavailable:
            return "process tap stream format is unavailable"
        case .hostClockUnavailable:
            return "host clock timebase is unavailable"
        }
    }
}

private final class ProcessTapWriterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var writer: ProcessTapRingBufferWriter?

    func set(_ writer: ProcessTapRingBufferWriter) {
        lock.withLock {
            self.writer = writer
        }
    }

    func write(
        inputTime: AudioTimeStamp,
        inputData: UnsafePointer<AudioBufferList>
    ) {
        lock.withLock {
            writer?.write(
                inputTime: inputTime,
                inputData: inputData
            )
            return ()
        }
    }
}
#endif
