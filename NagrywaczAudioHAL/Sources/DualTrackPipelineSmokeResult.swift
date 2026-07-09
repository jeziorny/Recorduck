import Foundation
import NagrywaczAudio

public struct DualTrackPipelineSmokeResult:
    Codable,
    Equatable,
    Sendable
{
    public let source: String
    public let success: Bool
    public let durationSeconds: Double
    public let microphonePackets: Int
    public let remotePackets: Int
    public let microphoneSegmentCount: Int
    public let remoteSegmentCount: Int
    public let microphoneSegments: [String]
    public let remoteSegments: [String]
    public let microphoneDroppedBufferCount: UInt64
    public let remoteDroppedBufferCount: UInt64
    public let microphoneWrittenBufferCount: UInt64
    public let remoteWrittenBufferCount: UInt64
    public let microphoneReadBufferCount: UInt64
    public let remoteReadBufferCount: UInt64
    public let microphoneMaximumFillCount: UInt64
    public let remoteMaximumFillCount: UInt64
    public let error: String?

    public static func make(
        durationSeconds: Double,
        segments: DualTrackCAFSegments,
        drainSummary: DualTrackAudioPipelineDrainSummary,
        error: String? = nil
    ) -> DualTrackPipelineSmokeResult {
        let producedBothTracks = !segments.microphone.isEmpty
            && !segments.remote.isEmpty
            && drainSummary.microphonePackets > 0
            && drainSummary.remotePackets > 0
        let hasNoDrops =
            drainSummary.microphoneMetrics.droppedBufferCount == 0
            && drainSummary.remoteMetrics.droppedBufferCount == 0
        let success = producedBothTracks && hasNoDrops && error == nil

        return DualTrackPipelineSmokeResult(
            source: "dual-track",
            success: success,
            durationSeconds: durationSeconds,
            microphonePackets: drainSummary.microphonePackets,
            remotePackets: drainSummary.remotePackets,
            microphoneSegmentCount: segments.microphone.count,
            remoteSegmentCount: segments.remote.count,
            microphoneSegments: segments.microphone.map(\.path),
            remoteSegments: segments.remote.map(\.path),
            microphoneDroppedBufferCount:
                drainSummary.microphoneMetrics.droppedBufferCount,
            remoteDroppedBufferCount:
                drainSummary.remoteMetrics.droppedBufferCount,
            microphoneWrittenBufferCount:
                drainSummary.microphoneMetrics.writtenBufferCount,
            remoteWrittenBufferCount:
                drainSummary.remoteMetrics.writtenBufferCount,
            microphoneReadBufferCount:
                drainSummary.microphoneMetrics.readBufferCount,
            remoteReadBufferCount:
                drainSummary.remoteMetrics.readBufferCount,
            microphoneMaximumFillCount:
                drainSummary.microphoneMetrics.maximumFillCount,
            remoteMaximumFillCount:
                drainSummary.remoteMetrics.maximumFillCount,
            error: error
                ?? (success ? nil : "dual-track smoke did not produce both tracks")
        )
    }

    public static func failure(
        durationSeconds: Double,
        error: String
    ) -> DualTrackPipelineSmokeResult {
        let emptyMetrics = SPSCAudioRingBufferMetrics(
            writtenBufferCount: 0,
            readBufferCount: 0,
            droppedBufferCount: 0,
            underrunCount: 0,
            maximumFillCount: 0,
            currentFillCount: 0
        )
        return make(
            durationSeconds: durationSeconds,
            segments: DualTrackCAFSegments(microphone: [], remote: []),
            drainSummary: DualTrackAudioPipelineDrainSummary(
                microphonePackets: 0,
                remotePackets: 0,
                microphoneMetrics: emptyMetrics,
                remoteMetrics: emptyMetrics
            ),
            error: error
        )
    }
}
