import Foundation
import NagrywaczCore

public enum PCMSampleEncoding: Sendable, Equatable {
    case float32
    case signedInt16
    case signedInt32

    public var bytesPerSample: Int {
        switch self {
        case .float32, .signedInt32:
            4
        case .signedInt16:
            2
        }
    }
}

public struct PCMStreamFormat: Sendable, Equatable {
    public let sampleRate: Double
    public let channelCount: UInt32
    public let sampleEncoding: PCMSampleEncoding
    public let isInterleaved: Bool

    public init(
        sampleRate: Double,
        channelCount: UInt32,
        sampleEncoding: PCMSampleEncoding,
        isInterleaved: Bool
    ) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.sampleEncoding = sampleEncoding
        self.isInterleaved = isInterleaved
    }
}

public struct CapturedAudioChunk: Sendable, Equatable {
    public let pcmData: Data
    public let sampleRate: Double
    public let channelCount: Int
    public let framePosition: Int64
    public let hostTime: UInt64

    public init(
        pcmData: Data,
        sampleRate: Double,
        channelCount: Int,
        framePosition: Int64,
        hostTime: UInt64
    ) {
        self.pcmData = pcmData
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.framePosition = framePosition
        self.hostTime = hostTime
    }
}

public protocol SystemAudioCapturing: AnyObject, Sendable {
    var isCapturing: Bool { get async }

    func start(
        ringBuffer: SPSCAudioRingBuffer
    ) async throws

    func stop() async
}

public protocol MicrophoneCapturing: AnyObject, Sendable {
    var isCapturing: Bool { get async }

    func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) async throws

    func stop() async
}
