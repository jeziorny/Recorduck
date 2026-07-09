import AVFAudio
import Foundation
import NagrywaczAudio

public enum RecordedAudioTrack: Sendable {
    case microphone
    case remote
}

public struct DualTrackCAFSegments: Sendable, Equatable {
    public let microphone: [URL]
    public let remote: [URL]

    public init(microphone: [URL], remote: [URL]) {
        self.microphone = microphone
        self.remote = remote
    }
}

public enum CAFSegmentWriterError: Error, Sendable, Equatable {
    case invalidSegmentFrameLimit
    case canonicalFormatUnavailable
    case invalidPCMByteCount
    case bufferAllocationFailed
    case missingBufferData
    case invalidPlacement
    case placementFrameCountMismatch
    case alreadyFinalized
}

public actor DualTrackCAFSegmentWriter {
    private let microphoneWriter: CAFSegmentWriter
    private let remoteWriter: CAFSegmentWriter
    private var finalized = false

    public init(
        rootDirectory: URL,
        segmentFrameLimit: UInt32 = 60 * 16_000
    ) throws {
        microphoneWriter = try CAFSegmentWriter(
            directory: rootDirectory.appendingPathComponent(
                "mic",
                isDirectory: true
            ),
            segmentFrameLimit: segmentFrameLimit
        )
        remoteWriter = try CAFSegmentWriter(
            directory: rootDirectory.appendingPathComponent(
                "remote",
                isDirectory: true
            ),
            segmentFrameLimit: segmentFrameLimit
        )
    }

    public func append(
        _ buffer: ConvertedPCM16Buffer,
        to track: RecordedAudioTrack
    ) async throws {
        guard !finalized else {
            throw CAFSegmentWriterError.alreadyFinalized
        }
        switch track {
        case .microphone:
            try await microphoneWriter.append(buffer)
        case .remote:
            try await remoteWriter.append(buffer)
        }
    }

    public func append(
        _ buffer: ConvertedPCM16Buffer,
        placement: AudioPacketPlacement,
        to track: RecordedAudioTrack
    ) async throws {
        guard !finalized else {
            throw CAFSegmentWriterError.alreadyFinalized
        }
        guard
            placement.startFrame >= 0,
            placement.frameCount > 0
        else {
            throw CAFSegmentWriterError.invalidPlacement
        }
        guard placement.frameCount == Int64(buffer.frameCount) else {
            throw CAFSegmentWriterError.placementFrameCountMismatch
        }
        switch track {
        case .microphone:
            try await microphoneWriter.append(
                buffer,
                at: placement.startFrame
            )
        case .remote:
            try await remoteWriter.append(
                buffer,
                at: placement.startFrame
            )
        }
    }

    public func finalize() async throws -> DualTrackCAFSegments {
        guard !finalized else {
            throw CAFSegmentWriterError.alreadyFinalized
        }
        finalized = true
        let microphone = await microphoneWriter.finalize()
        let remote = await remoteWriter.finalize()
        return DualTrackCAFSegments(
            microphone: microphone,
            remote: remote
        )
    }
}

private actor CAFSegmentWriter {
    private let directory: URL
    private let segmentFrameLimit: UInt32
    private let format: AVAudioFormat
    private var currentFile: AVAudioFile?
    private var currentFrameCount: UInt32 = 0
    private var nextSegmentIndex = 0
    private var segmentURLs: [URL] = []
    private var writtenFrameCount: Int64 = 0
    private var finalized = false

    init(
        directory: URL,
        segmentFrameLimit: UInt32
    ) throws {
        guard segmentFrameLimit > 0 else {
            throw CAFSegmentWriterError.invalidSegmentFrameLimit
        }
        guard
            let format = AVAudioFormat(
                commonFormat: .pcmFormatInt16,
                sampleRate: PCM16kMonoConverter.outputSampleRate,
                channels: 1,
                interleaved: true
            )
        else {
            throw CAFSegmentWriterError.canonicalFormatUnavailable
        }
        try FileManager.default.createDirectory(
            at: directory,
            withIntermediateDirectories: true
        )
        self.directory = directory
        self.segmentFrameLimit = segmentFrameLimit
        self.format = format
    }

    func append(_ buffer: ConvertedPCM16Buffer) throws {
        try append(buffer, at: writtenFrameCount)
    }

    func append(
        _ buffer: ConvertedPCM16Buffer,
        at startFrame: Int64
    ) throws {
        guard !finalized else {
            throw CAFSegmentWriterError.alreadyFinalized
        }
        let (expectedByteCount, overflow) = Int(buffer.frameCount)
            .multipliedReportingOverflow(by: MemoryLayout<Int16>.size)
        guard
            !overflow,
            buffer.frameCount > 0,
            buffer.pcmData.count == expectedByteCount
        else {
            throw CAFSegmentWriterError.invalidPCMByteCount
        }
        guard startFrame >= 0 else {
            throw CAFSegmentWriterError.invalidPlacement
        }

        if startFrame > writtenFrameCount {
            try appendSilence(
                frameCount: startFrame - writtenFrameCount
            )
        }

        let overlappedFrameCount = max(
            writtenFrameCount - startFrame,
            0
        )
        guard overlappedFrameCount < Int64(buffer.frameCount) else {
            return
        }

        var sourceFrameOffset = UInt32(overlappedFrameCount)
        while sourceFrameOffset < buffer.frameCount {
            try openSegmentIfNeeded()
            let availableFrameCount =
                segmentFrameLimit - currentFrameCount
            let frameCount = min(
                buffer.frameCount - sourceFrameOffset,
                availableFrameCount
            )
            try write(
                buffer.pcmData,
                sourceFrameOffset: sourceFrameOffset,
                frameCount: frameCount
            )
            sourceFrameOffset += frameCount
            currentFrameCount += frameCount
            writtenFrameCount += Int64(frameCount)

            if currentFrameCount == segmentFrameLimit {
                closeCurrentSegment()
            }
        }
    }

    func finalize() -> [URL] {
        finalized = true
        closeCurrentSegment()
        return segmentURLs
    }

    private func appendSilence(frameCount: Int64) throws {
        var remainingFrameCount = frameCount
        while remainingFrameCount > 0 {
            try openSegmentIfNeeded()
            let availableFrameCount =
                segmentFrameLimit - currentFrameCount
            let frameCount = UInt32(
                min(remainingFrameCount, Int64(availableFrameCount))
            )
            let (byteCount, overflow) = Int(frameCount)
                .multipliedReportingOverflow(
                    by: MemoryLayout<Int16>.size
                )
            guard !overflow else {
                throw CAFSegmentWriterError.invalidPlacement
            }
            try write(
                Data(count: byteCount),
                sourceFrameOffset: 0,
                frameCount: frameCount
            )
            currentFrameCount += frameCount
            writtenFrameCount += Int64(frameCount)
            remainingFrameCount -= Int64(frameCount)

            if currentFrameCount == segmentFrameLimit {
                closeCurrentSegment()
            }
        }
    }

    private func openSegmentIfNeeded() throws {
        guard currentFile == nil else {
            return
        }
        let filename = String(
            format: "segment-%06d.caf",
            nextSegmentIndex
        )
        let url = directory.appendingPathComponent(filename)
        currentFile = try AVAudioFile(
            forWriting: url,
            settings: format.settings,
            commonFormat: .pcmFormatInt16,
            interleaved: true
        )
        segmentURLs.append(url)
        nextSegmentIndex += 1
        currentFrameCount = 0
    }

    private func write(
        _ data: Data,
        sourceFrameOffset: UInt32,
        frameCount: UInt32
    ) throws {
        guard
            let pcmBuffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: frameCount
            )
        else {
            throw CAFSegmentWriterError.bufferAllocationFailed
        }
        pcmBuffer.frameLength = frameCount
        let buffers = UnsafeMutableAudioBufferListPointer(
            pcmBuffer.mutableAudioBufferList
        )
        guard
            let audioBuffer = buffers.first,
            let destination = audioBuffer.mData
        else {
            throw CAFSegmentWriterError.missingBufferData
        }

        let byteOffset = Int(sourceFrameOffset)
            * MemoryLayout<Int16>.size
        let byteCount = Int(frameCount) * MemoryLayout<Int16>.size
        try data.withUnsafeBytes { source in
            guard
                let sourceAddress = source.baseAddress,
                byteOffset + byteCount <= source.count
            else {
                throw CAFSegmentWriterError.invalidPCMByteCount
            }
            destination.copyMemory(
                from: sourceAddress.advanced(by: byteOffset),
                byteCount: byteCount
            )
        }

        guard let currentFile else {
            throw CAFSegmentWriterError.alreadyFinalized
        }
        try currentFile.write(from: pcmBuffer)
    }

    private func closeCurrentSegment() {
        currentFile = nil
        currentFrameCount = 0
    }
}
