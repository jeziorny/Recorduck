import AVFAudio
import CoreAudio
import NagrywaczAudio

public struct AVAudioPCMBufferRingWriter: Sendable {
    private let ringBuffer: SPSCAudioRingBuffer

    public init(ringBuffer: SPSCAudioRingBuffer) {
        self.ringBuffer = ringBuffer
    }

    @discardableResult
    @inline(__always)
    public func write(
        buffer: AVAudioPCMBuffer,
        time: AVAudioTime
    ) -> SPSCAudioRingBufferWriteResult {
        guard time.isHostTimeValid, time.isSampleTimeValid else {
            return ringBuffer.recordInvalidMetadataDrop()
        }
        guard
            let sampleEncoding = PCMSampleEncoding(
                commonFormat: buffer.format.commonFormat
            )
        else {
            return ringBuffer.recordInvalidMetadataDrop()
        }

        let buffers = UnsafeMutableAudioBufferListPointer(
            buffer.mutableAudioBufferList
        )
        var totalByteCount = 0
        for audioBuffer in buffers {
            let byteCount = Int(audioBuffer.mDataByteSize)
            guard byteCount == 0 || audioBuffer.mData != nil else {
                return ringBuffer.recordInvalidMetadataDrop()
            }
            let (nextTotal, overflow) = totalByteCount
                .addingReportingOverflow(byteCount)
            guard !overflow else {
                return ringBuffer.recordInvalidMetadataDrop()
            }
            totalByteCount = nextTotal
        }

        let metadata = SPSCAudioPacketMetadata(
            sampleRate: buffer.format.sampleRate,
            channelCount: buffer.format.channelCount,
            sampleEncoding: sampleEncoding,
            isInterleaved: buffer.format.isInterleaved,
            frameCount: buffer.frameLength,
            framePosition: time.sampleTime,
            hostTime: time.hostTime
        )
        return ringBuffer.write(
            byteCount: totalByteCount,
            metadata: metadata
        ) { destination in
            var offset = 0
            for audioBuffer in buffers {
                let byteCount = Int(audioBuffer.mDataByteSize)
                guard byteCount > 0, let source = audioBuffer.mData else {
                    continue
                }
                destination
                    .advanced(by: offset)
                    .copyMemory(from: source, byteCount: byteCount)
                offset += byteCount
            }
        }
    }
}

public struct ProcessTapRingBufferWriter: @unchecked Sendable {
    private let ringBuffer: SPSCAudioRingBuffer
    private let streamFormat: AudioStreamBasicDescription

    public init(
        ringBuffer: SPSCAudioRingBuffer,
        streamFormat: AudioStreamBasicDescription
    ) {
        self.ringBuffer = ringBuffer
        self.streamFormat = streamFormat
    }

    @discardableResult
    @inline(__always)
    public func write(
        inputTime: AudioTimeStamp,
        inputData: UnsafePointer<AudioBufferList>
    ) -> SPSCAudioRingBufferWriteResult {
        guard
            inputTime.mFlags.contains(.hostTimeValid),
            inputTime.mFlags.contains(.sampleTimeValid),
            inputTime.mSampleTime.isFinite,
            streamFormat.mSampleRate > 0,
            streamFormat.mBytesPerFrame > 0,
            streamFormat.mChannelsPerFrame > 0,
            let framePosition = Int64(exactly: inputTime.mSampleTime),
            let sampleEncoding = PCMSampleEncoding(
                streamFormat: streamFormat
            )
        else {
            return ringBuffer.recordInvalidMetadataDrop()
        }

        let mutableInputData = UnsafeMutablePointer(mutating: inputData)
        let buffers = UnsafeMutableAudioBufferListPointer(
            mutableInputData
        )
        guard let firstBuffer = buffers.first else {
            return ringBuffer.recordInvalidMetadataDrop()
        }

        var totalByteCount = 0
        for audioBuffer in buffers {
            let byteCount = Int(audioBuffer.mDataByteSize)
            guard byteCount == 0 || audioBuffer.mData != nil else {
                return ringBuffer.recordInvalidMetadataDrop()
            }
            let (nextTotal, overflow) = totalByteCount
                .addingReportingOverflow(byteCount)
            guard !overflow else {
                return ringBuffer.recordInvalidMetadataDrop()
            }
            totalByteCount = nextTotal
        }

        let frameCount =
            firstBuffer.mDataByteSize / streamFormat.mBytesPerFrame
        let metadata = SPSCAudioPacketMetadata(
            sampleRate: streamFormat.mSampleRate,
            channelCount: streamFormat.mChannelsPerFrame,
            sampleEncoding: sampleEncoding,
            isInterleaved:
                streamFormat.mFormatFlags
                & kAudioFormatFlagIsNonInterleaved == 0,
            frameCount: frameCount,
            framePosition: framePosition,
            hostTime: inputTime.mHostTime
        )
        return ringBuffer.write(
            byteCount: totalByteCount,
            metadata: metadata
        ) { destination in
            var offset = 0
            for audioBuffer in buffers {
                let byteCount = Int(audioBuffer.mDataByteSize)
                guard byteCount > 0, let source = audioBuffer.mData else {
                    continue
                }
                destination
                    .advanced(by: offset)
                    .copyMemory(from: source, byteCount: byteCount)
                offset += byteCount
            }
        }
    }
}

private extension PCMSampleEncoding {
    init?(commonFormat: AVAudioCommonFormat) {
        switch commonFormat {
        case .pcmFormatFloat32:
            self = .float32
        case .pcmFormatInt16:
            self = .signedInt16
        case .pcmFormatInt32:
            self = .signedInt32
        case .otherFormat, .pcmFormatFloat64:
            return nil
        @unknown default:
            return nil
        }
    }

    init?(streamFormat: AudioStreamBasicDescription) {
        guard streamFormat.mFormatID == kAudioFormatLinearPCM else {
            return nil
        }
        let flags = streamFormat.mFormatFlags
        if
            flags & kAudioFormatFlagIsFloat != 0,
            streamFormat.mBitsPerChannel == 32
        {
            self = .float32
        } else if
            flags & kAudioFormatFlagIsSignedInteger != 0,
            streamFormat.mBitsPerChannel == 16
        {
            self = .signedInt16
        } else if
            flags & kAudioFormatFlagIsSignedInteger != 0,
            streamFormat.mBitsPerChannel == 32
        {
            self = .signedInt32
        } else {
            return nil
        }
    }
}
