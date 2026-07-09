import AVFAudio
import Testing
@testable import NagrywaczAudioHAL

@Suite("AVAudio PCM chunk builder")
struct AVAudioPCMChunkBuilderTests {
    @Test("Copies PCM bytes and both AVAudioTime clocks")
    func copiesPCMAndTimestamps() throws {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 48_000,
                channels: 2,
                interleaved: false
            )
        )
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 2)
        )
        buffer.frameLength = 2
        let channels = try #require(buffer.floatChannelData)
        channels[0][0] = 0.25
        channels[0][1] = -0.5
        channels[1][0] = 0.75
        channels[1][1] = -1
        let time = AVAudioTime(
            hostTime: 123_456,
            sampleTime: 960,
            atRate: 48_000
        )

        let chunk = try AVAudioPCMChunkBuilder().makeChunk(
            buffer: buffer,
            time: time
        )

        #expect(chunk.sampleRate == 48_000)
        #expect(chunk.channelCount == 2)
        #expect(chunk.framePosition == 960)
        #expect(chunk.hostTime == 123_456)
        #expect(chunk.pcmData.count == 16)
    }

    @Test("Rejects timestamps without host time")
    func rejectsMissingHostTime() throws {
        let buffer = try makeMonoBuffer()
        let time = AVAudioTime(sampleTime: 0, atRate: 48_000)

        #expect(throws: AVAudioPCMChunkBuilderError.missingHostTime) {
            try AVAudioPCMChunkBuilder().makeChunk(
                buffer: buffer,
                time: time
            )
        }
    }

    @Test("Rejects timestamps without sample time")
    func rejectsMissingSampleTime() throws {
        let buffer = try makeMonoBuffer()
        let time = AVAudioTime(hostTime: 1)

        #expect(throws: AVAudioPCMChunkBuilderError.missingSampleTime) {
            try AVAudioPCMChunkBuilder().makeChunk(
                buffer: buffer,
                time: time
            )
        }
    }

    private func makeMonoBuffer() throws -> AVAudioPCMBuffer {
        let format = try #require(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 48_000,
                channels: 1,
                interleaved: false
            )
        )
        let buffer = try #require(
            AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1)
        )
        buffer.frameLength = 1
        return buffer
    }
}
