import AVFAudio
import CoreAudio
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Real-time audio ring writers")
struct RealtimeAudioRingWriterTests {
    @Test("AVAudio writer copies noninterleaved channels and timestamps")
    func avAudioWriterCopiesNoninterleavedAudio() throws {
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
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 32
        )
        let writer = AVAudioPCMBufferRingWriter(ringBuffer: ringBuffer)

        #expect(writer.write(buffer: buffer, time: time) == .written)

        var copiedBytes = [UInt8](repeating: 0, count: 32)
        let result = copiedBytes.withUnsafeMutableBytes {
            ringBuffer.read(into: $0.baseAddress, capacity: $0.count)
        }
        #expect(
            result == .packet(
                metadata: SPSCAudioPacketMetadata(
                    sampleRate: 48_000,
                    channelCount: 2,
                    sampleEncoding: .float32,
                    isInterleaved: false,
                    frameCount: 2,
                    framePosition: 960,
                    hostTime: 123_456
                ),
                byteCount: 16
            )
        )
        let copiedSamples = copiedBytes.withUnsafeBytes {
            Array($0.bindMemory(to: Float.self).prefix(4))
        }
        #expect(copiedSamples == [0.25, -0.5, 0.75, -1])
    }

    @Test("Process Tap writer copies an AudioBufferList without Data")
    func processTapWriterCopiesAudioBufferList() throws {
        let streamFormat = AudioStreamBasicDescription(
            mSampleRate: 48_000,
            mFormatID: kAudioFormatLinearPCM,
            mFormatFlags:
                kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 8,
            mFramesPerPacket: 1,
            mBytesPerFrame: 8,
            mChannelsPerFrame: 2,
            mBitsPerChannel: 32,
            mReserved: 0
        )
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 32
        )
        let writer = ProcessTapRingBufferWriter(
            ringBuffer: ringBuffer,
            streamFormat: streamFormat
        )
        var samples: [Float] = [0.1, -0.1, 0.2, -0.2]
        let timestamp = AudioTimeStamp(
            mSampleTime: 2_048,
            mHostTime: 987_654,
            mRateScalar: 1,
            mWordClockTime: 0,
            mSMPTETime: SMPTETime(),
            mFlags: [.sampleTimeValid, .hostTimeValid],
            mReserved: 0
        )

        let writeResult = samples.withUnsafeMutableBytes { bytes in
            var bufferList = AudioBufferList(
                mNumberBuffers: 1,
                mBuffers: AudioBuffer(
                    mNumberChannels: 2,
                    mDataByteSize: UInt32(bytes.count),
                    mData: bytes.baseAddress
                )
            )
            return withUnsafePointer(to: &bufferList) {
                writer.write(inputTime: timestamp, inputData: $0)
            }
        }
        #expect(writeResult == .written)

        var copiedBytes = [UInt8](repeating: 0, count: 32)
        let readResult = copiedBytes.withUnsafeMutableBytes {
            ringBuffer.read(into: $0.baseAddress, capacity: $0.count)
        }
        #expect(
            readResult == .packet(
                metadata: SPSCAudioPacketMetadata(
                    sampleRate: 48_000,
                    channelCount: 2,
                    frameCount: 2,
                    framePosition: 2_048,
                    hostTime: 987_654
                ),
                byteCount: 16
            )
        )
        #expect(
            copiedBytes.withUnsafeBytes {
                Array($0.bindMemory(to: Float.self).prefix(4))
            } == samples
        )
    }

    @Test("Writers count invalid timestamps as dropped buffers")
    func invalidTimestampsAreDropped() throws {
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
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 8
        )
        let writer = AVAudioPCMBufferRingWriter(ringBuffer: ringBuffer)

        #expect(
            writer.write(
                buffer: buffer,
                time: AVAudioTime(sampleTime: 0, atRate: 48_000)
            ) == .droppedInvalidMetadata
        )
        #expect(ringBuffer.metrics.droppedBufferCount == 1)
    }
}
