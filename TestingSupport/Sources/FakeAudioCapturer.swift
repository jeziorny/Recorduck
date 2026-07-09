import NagrywaczAudio

public actor FakeAudioCapturer: SystemAudioCapturing, MicrophoneCapturing {
    private var capturing = false
    private var ringBuffer: SPSCAudioRingBuffer?

    public init() {}

    public var isCapturing: Bool {
        capturing
    }

    public func start(
        ringBuffer: SPSCAudioRingBuffer
    ) {
        capturing = true
        self.ringBuffer = ringBuffer
    }

    public func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) {
        capturing = true
        self.ringBuffer = ringBuffer
    }

    public func stop() {
        capturing = false
        ringBuffer = nil
    }

    @discardableResult
    public func emit(_ chunk: CapturedAudioChunk) -> Bool {
        guard capturing, let ringBuffer else {
            return false
        }
        guard let channelCount = UInt32(exactly: chunk.channelCount) else {
            ringBuffer.recordInvalidMetadataDrop()
            return false
        }
        let result = chunk.pcmData.withUnsafeBytes {
            ringBuffer.write(
                from: $0.baseAddress,
                byteCount: $0.count,
                metadata: SPSCAudioPacketMetadata(
                    sampleRate: chunk.sampleRate,
                    channelCount: channelCount,
                    frameCount: 0,
                    framePosition: chunk.framePosition,
                    hostTime: chunk.hostTime
                )
            )
        }
        return result == .written
    }
}
