import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Dual-track pipeline smoke result")
struct DualTrackPipelineSmokeResultTests {
    @Test("Successful smoke result is privacy-safe and requires both tracks")
    func successfulResultRequiresBothTracks() throws {
        let result = DualTrackPipelineSmokeResult.make(
            durationSeconds: 2,
            segments: DualTrackCAFSegments(
                microphone: [URL(fileURLWithPath: "/tmp/mic.caf")],
                remote: [URL(fileURLWithPath: "/tmp/remote.caf")]
            ),
            drainSummary: DualTrackAudioPipelineDrainSummary(
                microphonePackets: 3,
                remotePackets: 4,
                microphoneMetrics: metrics(written: 3, read: 3, dropped: 0),
                remoteMetrics: metrics(written: 4, read: 4, dropped: 0)
            )
        )

        #expect(result.success)
        #expect(result.source == "dual-track")
        #expect(result.microphoneSegmentCount == 1)
        #expect(result.remoteSegmentCount == 1)
        #expect(result.microphonePackets == 3)
        #expect(result.remotePackets == 4)
        #expect(result.microphoneDroppedBufferCount == 0)
        #expect(result.remoteDroppedBufferCount == 0)

        let json = String(
            decoding: try JSONEncoder().encode(result),
            as: UTF8.self
        )
        #expect(!json.contains("pcm"))
        #expect(!json.contains("transcript"))
        #expect(!json.contains("audioData"))
    }

    @Test("Missing remote track fails the smoke")
    func missingRemoteTrackFails() {
        let result = DualTrackPipelineSmokeResult.make(
            durationSeconds: 2,
            segments: DualTrackCAFSegments(
                microphone: [URL(fileURLWithPath: "/tmp/mic.caf")],
                remote: []
            ),
            drainSummary: DualTrackAudioPipelineDrainSummary(
                microphonePackets: 1,
                remotePackets: 0,
                microphoneMetrics: metrics(written: 1, read: 1, dropped: 0),
                remoteMetrics: metrics(written: 0, read: 0, dropped: 0)
            )
        )

        #expect(!result.success)
        #expect(result.error == "dual-track smoke did not produce both tracks")
    }

    private func metrics(
        written: UInt64,
        read: UInt64,
        dropped: UInt64
    ) -> SPSCAudioRingBufferMetrics {
        SPSCAudioRingBufferMetrics(
            writtenBufferCount: written,
            readBufferCount: read,
            droppedBufferCount: dropped,
            underrunCount: 0,
            maximumFillCount: written,
            currentFillCount: 0
        )
    }
}
