import AVFAudio
import AudioToolbox
import CoreAudio
import Foundation
import NagrywaczAudio

public protocol MicrophoneCaptureBackend: Sendable {
    func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) throws

    func stop()
}

public actor AVAudioEngineMicrophoneCapture: MicrophoneCapturing {
    private let backend: any MicrophoneCaptureBackend
    private var capturing = false

    public init() {
        backend = AVAudioEngineMicrophoneBackend()
    }

    public init(backend: any MicrophoneCaptureBackend) {
        self.backend = backend
    }

    public var isCapturing: Bool {
        capturing
    }

    public func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) async throws {
        guard !capturing else {
            throw AVAudioEngineMicrophoneCaptureError.alreadyCapturing
        }
        try backend.start(deviceID: deviceID, ringBuffer: ringBuffer)
        capturing = true
    }

    public func stop() async {
        guard capturing else {
            return
        }
        backend.stop()
        capturing = false
    }
}

public enum AVAudioEngineMicrophoneCaptureError:
    Error,
    Sendable,
    Equatable
{
    case alreadyCapturing
}

public final class AVAudioEngineMicrophoneBackend:
    MicrophoneCaptureBackend,
    @unchecked Sendable
{
    private let engine: AVAudioEngine
    private let lock = NSLock()
    private var started = false

    public init(
        engine: AVAudioEngine = AVAudioEngine()
    ) {
        self.engine = engine
    }

    public func start(
        deviceID: String?,
        ringBuffer: SPSCAudioRingBuffer
    ) throws {
        try lock.withLock {
            guard !started else {
                throw AVAudioEngineMicrophoneBackendError.alreadyStarted
            }

            let inputNode = engine.inputNode
            if let deviceID {
                try selectInputDevice(
                    uid: deviceID,
                    inputNode: inputNode
                )
            }
            let format = inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                throw AVAudioEngineMicrophoneBackendError.invalidInputFormat
            }
            let ringWriter = AVAudioPCMBufferRingWriter(
                ringBuffer: ringBuffer
            )

            inputNode.installTap(
                onBus: 0,
                bufferSize: 1_024,
                format: format
            ) { buffer, time in
                ringWriter.write(buffer: buffer, time: time)
            }

            do {
                engine.prepare()
                try engine.start()
                started = true
            } catch {
                inputNode.removeTap(onBus: 0)
                throw error
            }
        }
    }

    public func stop() {
        lock.withLock {
            guard started else {
                return
            }
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            started = false
        }
    }

    private func selectInputDevice(
        uid: String,
        inputNode: AVAudioInputNode
    ) throws {
        let deviceID = try audioDeviceID(forUID: uid)
        guard let audioUnit = inputNode.audioUnit else {
            throw AVAudioEngineMicrophoneBackendError.missingAudioUnit
        }
        var selectedDeviceID = deviceID
        let status = AudioUnitSetProperty(
            audioUnit,
            kAudioOutputUnitProperty_CurrentDevice,
            kAudioUnitScope_Global,
            0,
            &selectedDeviceID,
            UInt32(MemoryLayout<AudioDeviceID>.size)
        )
        try check(status, operation: "select input device")
    }

    private func audioDeviceID(forUID uid: String) throws -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        var qualifier: CFString = uid as CFString
        try withUnsafePointer(to: &qualifier) { qualifierPointer in
            try check(
                AudioObjectGetPropertyData(
                    AudioObjectID(kAudioObjectSystemObject),
                    &address,
                    UInt32(MemoryLayout<CFString>.size),
                    qualifierPointer,
                    &dataSize,
                    &deviceID
                ),
                operation: "resolve input device UID"
            )
        }
        guard deviceID != kAudioObjectUnknown else {
            throw AVAudioEngineMicrophoneBackendError.deviceNotFound(uid)
        }
        return deviceID
    }

    private func check(_ status: OSStatus, operation: String) throws {
        guard status == noErr else {
            throw AVAudioEngineMicrophoneBackendError.coreAudio(
                operation: operation,
                status: status
            )
        }
    }
}

public enum AVAudioEngineMicrophoneBackendError:
    Error,
    Sendable,
    Equatable
{
    case alreadyStarted
    case invalidInputFormat
    case missingAudioUnit
    case deviceNotFound(String)
    case coreAudio(operation: String, status: OSStatus)
}
