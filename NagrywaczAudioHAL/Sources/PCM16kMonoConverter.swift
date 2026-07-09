import AVFAudio
import Foundation
import NagrywaczAudio

public struct ConvertedPCM16Buffer: Sendable, Equatable {
    public let pcmData: Data
    public let frameCount: UInt32

    public init(pcmData: Data, frameCount: UInt32) {
        self.pcmData = pcmData
        self.frameCount = frameCount
    }
}

public enum PCM16kMonoConverterError: Error, Sendable, Equatable {
    case invalidSourceFormat
    case converterUnavailable
    case bufferAllocationFailed
    case invalidInputByteCount
    case missingBufferData
    case conversionFailed
    case emptyOutput
}

public final class PCM16kMonoConverter {
    public static let outputSampleRate = 16_000.0

    private let sourceFormatDescription: PCMStreamFormat
    private let resamplingSourceFormat: AVAudioFormat
    private let outputFormat: AVAudioFormat
    private let converter: AVAudioConverter

    public init(sourceFormat: PCMStreamFormat) throws {
        guard
            sourceFormat.sampleRate > 0,
            sourceFormat.channelCount > 0,
            let avSourceFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sourceFormat.sampleRate,
                channels: 1,
                interleaved: false
            ),
            let avOutputFormat = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: Self.outputSampleRate,
                channels: 1,
                interleaved: true
            )
        else {
            throw PCM16kMonoConverterError.invalidSourceFormat
        }
        guard
            let converter = AVAudioConverter(
                from: avSourceFormat,
                to: avOutputFormat
            )
        else {
            throw PCM16kMonoConverterError.converterUnavailable
        }

        sourceFormatDescription = sourceFormat
        resamplingSourceFormat = avSourceFormat
        outputFormat = avOutputFormat
        self.converter = converter
        converter.primeMethod = .none
    }

    public func convert(
        pcmData: Data,
        frameCount: UInt32
    ) throws -> ConvertedPCM16Buffer {
        let expectedByteCount = try expectedInputByteCount(
            frameCount: frameCount
        )
        guard pcmData.count == expectedByteCount else {
            throw PCM16kMonoConverterError.invalidInputByteCount
        }
        let inputBuffer = try makeMonoInputBuffer(
            pcmData: pcmData,
            frameCount: frameCount
        )

        let ratio = Self.outputSampleRate
            / sourceFormatDescription.sampleRate
        let outputCapacity = AVAudioFrameCount(
            ceil(Double(frameCount) * ratio) + 32
        )
        guard
            let outputBuffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: outputCapacity
            )
        else {
            throw PCM16kMonoConverterError.bufferAllocationFailed
        }

        let inputProvider = ConverterInputProvider(buffer: inputBuffer)
        var conversionError: NSError?
        let status = converter.convert(
            to: outputBuffer,
            error: &conversionError
        ) {
            requestedFrameCount,
            inputStatus in
            inputProvider.provide(
                requestedFrameCount: requestedFrameCount,
                status: inputStatus
            )
        }
        guard
            conversionError == nil,
            !inputProvider.didFail,
            status == .haveData || status == .inputRanDry
        else {
            throw PCM16kMonoConverterError.conversionFailed
        }
        guard outputBuffer.frameLength > 0 else {
            throw PCM16kMonoConverterError.emptyOutput
        }

        let buffers = UnsafeMutableAudioBufferListPointer(
            outputBuffer.mutableAudioBufferList
        )
        guard
            let audioBuffer = buffers.first,
            let bytes = audioBuffer.mData
        else {
            throw PCM16kMonoConverterError.missingBufferData
        }
        return ConvertedPCM16Buffer(
            pcmData: Data(
                bytes: bytes,
                count: Int(audioBuffer.mDataByteSize)
            ),
            frameCount: outputBuffer.frameLength
        )
    }

    private func expectedInputByteCount(
        frameCount: UInt32
    ) throws -> Int {
        let (framesAndChannels, firstOverflow) = Int(frameCount)
            .multipliedReportingOverflow(
                by: Int(sourceFormatDescription.channelCount)
            )
        let (byteCount, secondOverflow) = framesAndChannels
            .multipliedReportingOverflow(
                by: sourceFormatDescription.sampleEncoding.bytesPerSample
            )
        guard !firstOverflow, !secondOverflow else {
            throw PCM16kMonoConverterError.invalidInputByteCount
        }
        return byteCount
    }

    private func makeMonoInputBuffer(
        pcmData: Data,
        frameCount: UInt32
    ) throws -> AVAudioPCMBuffer {
        guard
            let inputBuffer = AVAudioPCMBuffer(
                pcmFormat: resamplingSourceFormat,
                frameCapacity: frameCount
            ),
            let monoChannel = inputBuffer.floatChannelData?[0]
        else {
            throw PCM16kMonoConverterError.bufferAllocationFailed
        }
        inputBuffer.frameLength = frameCount

        try pcmData.withUnsafeBytes { sourceBytes in
            guard sourceBytes.baseAddress != nil else {
                throw PCM16kMonoConverterError.missingBufferData
            }

            let channels = Int(sourceFormatDescription.channelCount)
            let frames = Int(frameCount)
            for frame in 0..<frames {
                var sum: Float = 0
                for channel in 0..<channels {
                    let sampleIndex: Int
                    if sourceFormatDescription.isInterleaved {
                        sampleIndex = frame * channels + channel
                    } else {
                        sampleIndex = channel * frames + frame
                    }
                    sum += sample(
                        at: sampleIndex,
                        in: sourceBytes,
                        encoding:
                            sourceFormatDescription.sampleEncoding
                    )
                }
                monoChannel[frame] = sum / Float(channels)
            }
        }
        return inputBuffer
    }

    private func sample(
        at index: Int,
        in bytes: UnsafeRawBufferPointer,
        encoding: PCMSampleEncoding
    ) -> Float {
        switch encoding {
        case .float32:
            return bytes.bindMemory(to: Float.self)[index]
        case .signedInt16:
            return Float(bytes.bindMemory(to: Int16.self)[index])
                / 32_768
        case .signedInt32:
            return Float(bytes.bindMemory(to: Int32.self)[index])
                / 2_147_483_648
        }
    }
}

private final class ConverterInputProvider: @unchecked Sendable {
    private let lock = NSLock()
    private let buffer: AVAudioPCMBuffer
    private var frameOffset: AVAudioFrameCount = 0
    private var failed = false

    init(buffer: AVAudioPCMBuffer) {
        self.buffer = buffer
    }

    var didFail: Bool {
        lock.withLock { failed }
    }

    func provide(
        requestedFrameCount: AVAudioPacketCount,
        status: UnsafeMutablePointer<AVAudioConverterInputStatus>
    ) -> AVAudioBuffer? {
        lock.withLock {
            let remainingFrameCount = buffer.frameLength - frameOffset
            guard remainingFrameCount > 0 else {
                status.pointee = .noDataNow
                return nil
            }
            let providedFrameCount = min(
                AVAudioFrameCount(requestedFrameCount),
                remainingFrameCount
            )
            guard
                providedFrameCount > 0,
                let chunk = AVAudioPCMBuffer(
                    pcmFormat: buffer.format,
                    frameCapacity: providedFrameCount
                ),
                let source = buffer.floatChannelData?[0],
                let destination = chunk.floatChannelData?[0]
            else {
                failed = true
                status.pointee = .noDataNow
                return nil
            }
            destination.update(
                from: source.advanced(by: Int(frameOffset)),
                count: Int(providedFrameCount)
            )
            chunk.frameLength = providedFrameCount
            frameOffset += providedFrameCount
            status.pointee = .haveData
            return chunk
        }
    }
}
