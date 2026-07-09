import Foundation
import Testing
@testable import NagrywaczAudio

@Suite("Monotonic audio timeline")
struct AudioTimelineTests {
    @Test("Converts microphone and remote host ticks onto one axis")
    func convertsSharedHostTime() throws {
        let timeline = try MonotonicAudioTimeline(
            originHostTime: 10_000_000_000,
            ticksPerSecond: 1_000_000_000
        )

        #expect(try timeline.seconds(at: 10_000_000_000) == 0)
        #expect(try timeline.seconds(at: 10_250_000_000) == 0.25)
        #expect(try timeline.seconds(at: 11_500_000_000) == 1.5)
    }

    @Test("Rejects an invalid host clock frequency")
    func rejectsInvalidFrequency() {
        #expect(
            throws: MonotonicAudioTimelineError.invalidTicksPerSecond
        ) {
            try MonotonicAudioTimeline(
                originHostTime: 0,
                ticksPerSecond: 0
            )
        }
    }

    @Test("Rejects timestamps before the session origin")
    func rejectsTimestampBeforeOrigin() throws {
        let timeline = try MonotonicAudioTimeline(
            originHostTime: 100,
            ticksPerSecond: 10
        )

        #expect(
            throws:
                MonotonicAudioTimelineError.timestampBeforeOrigin(
                    hostTime: 99,
                    origin: 100
                )
        ) {
            try timeline.seconds(at: 99)
        }
    }

    @Test("Captured chunks retain both sample and host clocks")
    func chunkRetainsBothClocks() {
        let chunk = CapturedAudioChunk(
            pcmData: Data([1, 2]),
            sampleRate: 48_000,
            channelCount: 1,
            framePosition: 960,
            hostTime: 123_456
        )

        #expect(chunk.framePosition == 960)
        #expect(chunk.hostTime == 123_456)
    }

    @Test("Different source sample rates align on the shared host clock")
    func alignsDifferentSourceSampleRates() throws {
        let timeline = try MonotonicAudioTimeline(
            originHostTime: 1_000_000,
            ticksPerSecond: 1_000_000
        )
        var microphone = try AudioTrackTimeline(
            timeline: timeline,
            targetSampleRate: 16_000,
            toleranceFrames: 2
        )
        var remote = try AudioTrackTimeline(
            timeline: timeline,
            targetSampleRate: 16_000,
            toleranceFrames: 2
        )

        let microphonePlacement = try microphone.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 24_000,
                hostTime: 1_500_000
            )
        )
        let remotePlacement = try remote.place(
            packet(
                sampleRate: 44_100,
                frameCount: 441,
                framePosition: 44_100,
                hostTime: 1_500_000
            )
        )

        #expect(microphonePlacement.startFrame == 8_000)
        #expect(remotePlacement.startFrame == 8_000)
        #expect(microphonePlacement.frameCount == 160)
        #expect(remotePlacement.frameCount == 160)
    }

    @Test("Continuous packets remain contiguous after resampling")
    func keepsContinuousPacketsContiguous() throws {
        var track = try trackTimeline()

        let first = try track.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 9_600,
                hostTime: 2_000_000
            )
        )
        let second = try track.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 10_080,
                hostTime: 2_010_000
            )
        )

        #expect(first.continuity == .firstPacket)
        #expect(second.continuity == .continuous)
        #expect(second.startFrame == first.endFrame)
        #expect(second.hostDriftFrames == 0)
    }

    @Test("Explicit converted frame count drives placement length")
    func explicitConvertedFrameCountDrivesPlacementLength() throws {
        var track = try trackTimeline()

        let first = try track.place(
            packet(
                sampleRate: 44_100,
                frameCount: 1_024,
                framePosition: 0,
                hostTime: 2_000_000
            ),
            outputFrameCount: 371
        )
        let second = try track.place(
            packet(
                sampleRate: 44_100,
                frameCount: 1_024,
                framePosition: 1_024,
                hostTime: 2_023_220
            ),
            outputFrameCount: 372
        )

        #expect(first.frameCount == 371)
        #expect(second.startFrame == 371)
        #expect(second.frameCount == 372)
    }

    @Test("Detects source-clock gaps and overlaps")
    func detectsGapsAndOverlaps() throws {
        var gapTrack = try trackTimeline()
        _ = try gapTrack.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 0,
                hostTime: 2_000_000
            )
        )
        let gap = try gapTrack.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 10_080,
                hostTime: 2_210_000
            )
        )

        var overlapTrack = try trackTimeline()
        _ = try overlapTrack.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 0,
                hostTime: 2_000_000
            )
        )
        let overlap = try overlapTrack.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 240,
                hostTime: 2_005_000
            )
        )

        #expect(gap.continuity == .gap(frameCount: 3_200))
        #expect(overlap.continuity == .overlap(frameCount: 80))
    }

    @Test("Measures host drift against the source sample clock")
    func measuresHostDrift() throws {
        var track = try trackTimeline()
        _ = try track.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 0,
                hostTime: 2_000_000
            )
        )

        let placement = try track.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 480,
                hostTime: 2_010_625
            )
        )

        #expect(placement.startFrame == 160)
        #expect(placement.hostDriftFrames == 10)
        #expect(track.maximumAbsoluteHostDriftFrames == 10)
    }

    @Test("Rejects invalid packet metadata without advancing the cursor")
    func rejectsInvalidPacketMetadata() throws {
        var track = try trackTimeline()

        #expect(throws: AudioTrackTimelineError.invalidSampleRate) {
            try track.place(
                packet(
                    sampleRate: 0,
                    frameCount: 480,
                    framePosition: 0,
                    hostTime: 2_000_000
                )
            )
        }

        let first = try track.place(
            packet(
                sampleRate: 48_000,
                frameCount: 480,
                framePosition: 0,
                hostTime: 2_000_000
            )
        )
        #expect(first.continuity == .firstPacket)
    }

    private func trackTimeline() throws -> AudioTrackTimeline {
        try AudioTrackTimeline(
            timeline: MonotonicAudioTimeline(
                originHostTime: 2_000_000,
                ticksPerSecond: 1_000_000
            ),
            targetSampleRate: 16_000,
            toleranceFrames: 2
        )
    }

    private func packet(
        sampleRate: Double,
        frameCount: UInt32,
        framePosition: Int64,
        hostTime: UInt64
    ) -> SPSCAudioPacketMetadata {
        SPSCAudioPacketMetadata(
            sampleRate: sampleRate,
            channelCount: 1,
            frameCount: frameCount,
            framePosition: framePosition,
            hostTime: hostTime
        )
    }
}
