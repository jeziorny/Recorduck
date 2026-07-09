import Foundation
import NagrywaczAudio

public enum DualTrackAudioPipelineError:
    Error,
    Sendable,
    Equatable
{
    case packetTooLarge
    case invalidDestination
}

public struct DualTrackAudioPipelineDrainSummary:
    Sendable,
    Equatable
{
    public let microphonePackets: Int
    public let remotePackets: Int
    public let microphoneMetrics: SPSCAudioRingBufferMetrics
    public let remoteMetrics: SPSCAudioRingBufferMetrics

    public init(
        microphonePackets: Int,
        remotePackets: Int,
        microphoneMetrics: SPSCAudioRingBufferMetrics,
        remoteMetrics: SPSCAudioRingBufferMetrics
    ) {
        self.microphonePackets = microphonePackets
        self.remotePackets = remotePackets
        self.microphoneMetrics = microphoneMetrics
        self.remoteMetrics = remoteMetrics
    }
}

public actor DualTrackAudioPipeline {
    private let writer: DualTrackCAFSegmentWriter
    private let drainBufferByteCount: Int
    private var microphoneTimeline: AudioTrackTimeline
    private var remoteTimeline: AudioTrackTimeline
    private var microphoneConverter: PCM16kMonoConverter?
    private var remoteConverter: PCM16kMonoConverter?
    private var microphoneFormat: PCMStreamFormat?
    private var remoteFormat: PCMStreamFormat?

    public init(
        rootDirectory: URL,
        timeline: MonotonicAudioTimeline,
        segmentFrameLimit: UInt32 = 60 * 16_000,
        targetSampleRate: Double = PCM16kMonoConverter.outputSampleRate,
        toleranceFrames: Int64 = 2,
        drainBufferByteCount: Int = 1_048_576
    ) throws {
        writer = try DualTrackCAFSegmentWriter(
            rootDirectory: rootDirectory,
            segmentFrameLimit: segmentFrameLimit
        )
        microphoneTimeline = try AudioTrackTimeline(
            timeline: timeline,
            targetSampleRate: targetSampleRate,
            toleranceFrames: toleranceFrames
        )
        remoteTimeline = try AudioTrackTimeline(
            timeline: timeline,
            targetSampleRate: targetSampleRate,
            toleranceFrames: toleranceFrames
        )
        self.drainBufferByteCount = drainBufferByteCount
    }

    public func drain(
        microphone: SPSCAudioRingBuffer,
        remote: SPSCAudioRingBuffer
    ) async throws -> DualTrackAudioPipelineDrainSummary {
        let microphonePackets = try await drain(
            microphone,
            track: .microphone
        )
        let remotePackets = try await drain(
            remote,
            track: .remote
        )
        return DualTrackAudioPipelineDrainSummary(
            microphonePackets: microphonePackets,
            remotePackets: remotePackets,
            microphoneMetrics: microphone.metrics,
            remoteMetrics: remote.metrics
        )
    }

    public func finalize() async throws -> DualTrackCAFSegments {
        try await writer.finalize()
    }

    private func drain(
        _ ringBuffer: SPSCAudioRingBuffer,
        track: RecordedAudioTrack
    ) async throws -> Int {
        var packetCount = 0
        var scratch = [UInt8](
            repeating: 0,
            count: drainBufferByteCount
        )

        while true {
            let readResult = scratch.withUnsafeMutableBytes {
                ringBuffer.read(
                    into: $0.baseAddress,
                    capacity: $0.count
                )
            }

            switch readResult {
            case let .packet(metadata, byteCount):
                let packetData = Data(scratch.prefix(byteCount))
                try await append(
                    packetData,
                    byteCount: byteCount,
                    metadata: metadata,
                    track: track
                )
                packetCount += 1
            case .empty:
                return packetCount
            case .destinationTooSmall:
                throw DualTrackAudioPipelineError.packetTooLarge
            case .invalidDestination:
                throw DualTrackAudioPipelineError.invalidDestination
            }
        }
    }

    private func append(
        _ packetData: Data,
        byteCount: Int,
        metadata: SPSCAudioPacketMetadata,
        track: RecordedAudioTrack
    ) async throws {
        let converter = try converter(
            for: metadata.streamFormat,
            track: track
        )
        let converted = try converter.convert(
            pcmData: packetData,
            frameCount: metadata.frameCount
        )
        let placement: AudioPacketPlacement
        switch track {
        case .microphone:
            placement = try microphoneTimeline.place(
                metadata,
                outputFrameCount: converted.frameCount
            )
        case .remote:
            placement = try remoteTimeline.place(
                metadata,
                outputFrameCount: converted.frameCount
            )
        }
        try await writer.append(
            converted,
            placement: placement,
            to: track
        )
        _ = byteCount
    }

    private func converter(
        for format: PCMStreamFormat,
        track: RecordedAudioTrack
    ) throws -> PCM16kMonoConverter {
        switch track {
        case .microphone:
            if microphoneFormat != format {
                microphoneConverter = try PCM16kMonoConverter(
                    sourceFormat: format
                )
                microphoneFormat = format
            }
            return microphoneConverter!
        case .remote:
            if remoteFormat != format {
                remoteConverter = try PCM16kMonoConverter(
                    sourceFormat: format
                )
                remoteFormat = format
            }
            return remoteConverter!
        }
    }
}
