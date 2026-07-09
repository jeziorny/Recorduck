import AVFAudio
import Foundation
import NagrywaczAudio

public struct AVAudioPCMChunkBuilder: Sendable {
    public init() {}

    public func makeChunk(
        buffer: AVAudioPCMBuffer,
        time: AVAudioTime
    ) throws -> CapturedAudioChunk {
        guard time.isHostTimeValid else {
            throw AVAudioPCMChunkBuilderError.missingHostTime
        }
        guard time.isSampleTimeValid else {
            throw AVAudioPCMChunkBuilderError.missingSampleTime
        }

        let buffers = UnsafeMutableAudioBufferListPointer(
            buffer.mutableAudioBufferList
        )
        let byteCount = buffers.reduce(into: 0) {
            $0 += Int($1.mDataByteSize)
        }
        var pcmData = Data()
        pcmData.reserveCapacity(byteCount)

        for audioBuffer in buffers {
            guard audioBuffer.mDataByteSize > 0 else {
                continue
            }
            guard let data = audioBuffer.mData else {
                throw AVAudioPCMChunkBuilderError.missingBufferData
            }
            pcmData.append(
                data.assumingMemoryBound(to: UInt8.self),
                count: Int(audioBuffer.mDataByteSize)
            )
        }

        return CapturedAudioChunk(
            pcmData: pcmData,
            sampleRate: buffer.format.sampleRate,
            channelCount: Int(buffer.format.channelCount),
            framePosition: time.sampleTime,
            hostTime: time.hostTime
        )
    }
}

public enum AVAudioPCMChunkBuilderError: Error, Sendable, Equatable {
    case missingHostTime
    case missingSampleTime
    case missingBufferData
}
