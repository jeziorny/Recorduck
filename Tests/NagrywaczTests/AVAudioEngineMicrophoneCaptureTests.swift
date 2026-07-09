import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("AVAudioEngine microphone capture")
struct AVAudioEngineMicrophoneCaptureTests {
    @Test("Starts selected device with a preallocated ring buffer")
    func startsWithRingBuffer() async throws {
        let backend = StubMicrophoneCaptureBackend()
        let capture = AVAudioEngineMicrophoneCapture(backend: backend)
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 4,
            bytesPerSlot: 4_096
        )

        try await capture.start(
            deviceID: "usb-microphone",
            ringBuffer: ringBuffer
        )

        #expect(await capture.isCapturing)
        #expect(backend.startedDeviceID == "usb-microphone")
        #expect(backend.startedRingBuffer === ringBuffer)
    }

    @Test("Rejects starting an active microphone capture")
    func rejectsDuplicateStart() async throws {
        let capture = AVAudioEngineMicrophoneCapture(
            backend: StubMicrophoneCaptureBackend()
        )
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 8
        )
        try await capture.start(deviceID: nil, ringBuffer: ringBuffer)

        await #expect(
            throws: AVAudioEngineMicrophoneCaptureError.alreadyCapturing
        ) {
            try await capture.start(
                deviceID: nil,
                ringBuffer: ringBuffer
            )
        }
    }

    @Test("Failed engine start leaves capture idle")
    func failedStartLeavesCaptureIdle() async {
        let backend = StubMicrophoneCaptureBackend(
            startError: MicrophoneTestFailure.start
        )
        let capture = AVAudioEngineMicrophoneCapture(backend: backend)
        let ringBuffer = try! SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 8
        )

        await #expect(throws: MicrophoneTestFailure.start) {
            try await capture.start(
                deviceID: nil,
                ringBuffer: ringBuffer
            )
        }
        #expect(await !capture.isCapturing)
    }

    @Test("Stop is idempotent and suppresses later chunks")
    func stopsIdempotently() async throws {
        let backend = StubMicrophoneCaptureBackend()
        let capture = AVAudioEngineMicrophoneCapture(backend: backend)
        let ringBuffer = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 8
        )
        try await capture.start(deviceID: nil, ringBuffer: ringBuffer)

        await capture.stop()
        await capture.stop()

        #expect(await !capture.isCapturing)
        #expect(backend.stopCount == 1)
    }
}

private enum MicrophoneTestFailure: Error {
    case start
}

private final class StubMicrophoneCaptureBackend:
    MicrophoneCaptureBackend,
    @unchecked Sendable
{
    private let lock = NSLock()
    private let startError: Error?
    private var storedDeviceID: String?
    private var storedRingBuffer: SPSCAudioRingBuffer?
    private var storedStopCount = 0

    init(startError: Error? = nil) {
        self.startError = startError
    }

    var startedDeviceID: String? {
        lock.withLock { storedDeviceID }
    }

    var stopCount: Int {
        lock.withLock { storedStopCount }
    }

    var startedRingBuffer: SPSCAudioRingBuffer? {
        lock.withLock { storedRingBuffer }
    }

    func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) throws {
        if let startError {
            throw startError
        }
        lock.withLock {
            storedDeviceID = deviceID
            storedRingBuffer = ringBuffer
        }
    }

    func stop() {
        lock.withLock {
            storedRingBuffer = nil
            storedStopCount += 1
        }
    }
}
