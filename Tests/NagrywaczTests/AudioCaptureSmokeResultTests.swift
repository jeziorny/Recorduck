import Foundation
import Testing
@testable import NagrywaczAudio

@Suite("Audio capture smoke result")
struct AudioCaptureSmokeResultTests {
    @Test("Valid microphone packet metadata produces a privacy-safe success")
    func validMicrophonePacketProducesSuccess() throws {
        let metadata = SPSCAudioPacketMetadata(
            sampleRate: 48_000,
            channelCount: 2,
            frameCount: 1_024,
            framePosition: 2_048,
            hostTime: 123_456
        )
        let metrics = SPSCAudioRingBufferMetrics(
            writtenBufferCount: 3,
            readBufferCount: 1,
            droppedBufferCount: 0,
            underrunCount: 2,
            maximumFillCount: 2,
            currentFillCount: 0
        )

        let result = AudioCaptureSmokeResult.microphone(
            packet: metadata,
            byteCount: 8_192,
            metrics: metrics
        )

        #expect(result.success)
        #expect(result.source == "microphone")
        #expect(result.sampleRate == 48_000)
        #expect(result.channelCount == 2)
        #expect(result.frameCount == 1_024)
        #expect(result.framePosition == 2_048)
        #expect(result.hostTime == 123_456)
        #expect(result.byteCount == 8_192)
        #expect(result.writtenBufferCount == 3)
        #expect(result.droppedBufferCount == 0)

        let json = String(
            decoding: try JSONEncoder().encode(result),
            as: UTF8.self
        )
        #expect(!json.contains("pcm"))
        #expect(!json.contains("audioData"))
    }

    @Test("Missing microphone packet produces a failure with metrics")
    func missingMicrophonePacketProducesFailure() {
        let metrics = SPSCAudioRingBufferMetrics(
            writtenBufferCount: 0,
            readBufferCount: 0,
            droppedBufferCount: 0,
            underrunCount: 4,
            maximumFillCount: 0,
            currentFillCount: 0
        )

        let result = AudioCaptureSmokeResult.microphone(
            packet: nil,
            byteCount: nil,
            metrics: metrics,
            error: "microphone did not deliver buffers"
        )

        #expect(!result.success)
        #expect(result.source == "microphone")
        #expect(result.sampleRate == nil)
        #expect(result.byteCount == nil)
        #expect(result.underrunCount == 4)
        #expect(result.error == "microphone did not deliver buffers")
    }
}
