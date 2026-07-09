import AVFAudio
import Foundation
import Testing
@testable import NagrywaczCore
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Dual-track CAF segment writer")
struct CAFSegmentWriterIntegrationTests {
    @Test("Rotates segments and never mixes microphone with remote audio")
    func writesIndependentTracks() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 1_600
        )
        let microphone = pcm16Buffer(
            sample: 1_000,
            frameCount: 2_400
        )
        let remote = pcm16Buffer(
            sample: -2_000,
            frameCount: 2_400
        )

        try await writer.append(microphone, to: .microphone)
        try await writer.append(remote, to: .remote)
        let result = try await writer.finalize()

        #expect(result.microphone.count == 2)
        #expect(result.remote.count == 2)
        #expect(
            result.microphone.map(\.lastPathComponent)
                == ["segment-000000.caf", "segment-000001.caf"]
        )
        #expect(
            try result.microphone.map(frameLength).reduce(0, +) == 2_400
        )
        #expect(
            try result.remote.map(frameLength).reduce(0, +) == 2_400
        )
        #expect(try averageSample(result.microphone) > 0)
        #expect(try averageSample(result.remote) < 0)
        #expect(
            result.microphone.allSatisfy {
                $0.deletingLastPathComponent().lastPathComponent
                    == "mic"
            }
        )
        #expect(
            result.remote.allSatisfy {
                $0.deletingLastPathComponent().lastPathComponent
                    == "remote"
            }
        )
    }

    @Test("Produces mono signed 16-bit CAF at 16 kHz")
    func writesCanonicalFormat() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 16_000
        )

        try await writer.append(
            pcm16Buffer(sample: 123, frameCount: 160),
            to: .microphone
        )
        let result = try await writer.finalize()
        let url = try #require(result.microphone.first)
        let file = try AVAudioFile(forReading: url)

        #expect(file.fileFormat.sampleRate == 16_000)
        #expect(file.fileFormat.channelCount == 1)
        #expect(file.fileFormat.commonFormat == .pcmFormatInt16)
        #expect(file.length == 160)
    }

    @Test("Default rotation is exactly 60 seconds at 16 kHz and keeps closed segments immutable")
    func defaultRotationIsSixtySecondsAndKeepsClosedSegmentsImmutable() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(rootDirectory: root)
        let firstSegmentURL = root
            .appendingPathComponent("mic", isDirectory: true)
            .appendingPathComponent("segment-000000.caf")

        try await writer.append(
            pcm16Buffer(sample: 321, frameCount: 960_001),
            to: .microphone
        )
        #expect(try frameLength(at: firstSegmentURL) == 960_000)
        let closedSegmentByteCount = try fileByteCount(firstSegmentURL)

        try await writer.append(
            pcm16Buffer(sample: 654, frameCount: 999),
            to: .microphone
        )
        #expect(try frameLength(at: firstSegmentURL) == 960_000)
        #expect(try fileByteCount(firstSegmentURL) == closedSegmentByteCount)

        let result = try await writer.finalize()

        #expect(result.microphone.count == 2)
        #expect(try frameLength(at: result.microphone[0]) == 960_000)
        #expect(try frameLength(at: result.microphone[1]) == 1_000)
        #expect(try totalFrameLength(result.microphone) == 961_000)
    }

    @Test("Uses the shared timeline to preserve track alignment")
    func preservesTrackAlignment() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 1_600
        )

        try await writer.append(
            pcm16Buffer(sample: 1_000, frameCount: 160),
            placement: placement(startFrame: 0, frameCount: 160),
            to: .microphone
        )
        try await writer.append(
            pcm16Buffer(sample: -2_000, frameCount: 160),
            placement: placement(startFrame: 160, frameCount: 160),
            to: .remote
        )
        let result = try await writer.finalize()

        #expect(try totalFrameLength(result.microphone) == 160)
        #expect(try totalFrameLength(result.remote) == 320)
        let remoteSamples = try samples(result.remote)
        #expect(remoteSamples.prefix(160).allSatisfy { $0 == 0 })
        #expect(remoteSamples.suffix(160).allSatisfy { $0 < 0 })
    }

    @Test("Trims overlapping input instead of shifting later audio")
    func trimsOverlap() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 1_600
        )

        try await writer.append(
            pcm16Buffer(sample: 1_000, frameCount: 160),
            placement: placement(startFrame: 0, frameCount: 160),
            to: .microphone
        )
        try await writer.append(
            pcm16Buffer(sample: 2_000, frameCount: 160),
            placement: placement(startFrame: 80, frameCount: 160),
            to: .microphone
        )
        let result = try await writer.finalize()
        let microphoneSamples = try samples(result.microphone)

        #expect(microphoneSamples.count == 240)
        #expect(
            microphoneSamples.prefix(160).allSatisfy {
                $0 > 900 && $0 < 1_100
            }
        )
        #expect(
            microphoneSamples.suffix(80).allSatisfy {
                $0 > 1_900 && $0 < 2_100
            }
        )
    }

    @Test("Rejects a placement that does not describe the converted buffer")
    func rejectsMismatchedPlacement() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 1_600
        )

        await #expect(
            throws: CAFSegmentWriterError.placementFrameCountMismatch
        ) {
            try await writer.append(
                pcm16Buffer(sample: 1_000, frameCount: 160),
                placement: placement(startFrame: 0, frameCount: 159),
                to: .microphone
            )
        }
    }

    @Test("CAF recovery validator accepts readable CAF and rejects truncated files")
    func cafRecoveryValidatorClassifiesReadableAndCorruptFiles() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let writer = try DualTrackCAFSegmentWriter(
            rootDirectory: root,
            segmentFrameLimit: 1_600
        )
        try await writer.append(
            pcm16Buffer(sample: 123, frameCount: 160),
            to: .microphone
        )
        let segments = try await writer.finalize()
        let readableURL = try #require(segments.microphone.first)
        let corruptURL = root
            .appendingPathComponent("mic", isDirectory: true)
            .appendingPathComponent("segment-000001.caf")
        try Data("not-a-caf".utf8).write(to: corruptURL)

        let validator = CAFRecordingSegmentValidator()

        #expect(
            try await validator.validate(
                RecordingSegment(
                    track: .microphone,
                    index: 0,
                    url: readableURL
                )
            ) == .valid(frameCount: 160)
        )
        #expect(
            try await validator.validate(
                RecordingSegment(
                    track: .microphone,
                    index: 1,
                    url: corruptURL
                )
            ) == .invalid(.unreadable)
        )
    }

    private func pcm16Buffer(
        sample: Int16,
        frameCount: Int
    ) -> ConvertedPCM16Buffer {
        let samples = [Int16](repeating: sample, count: frameCount)
        let data = samples.withUnsafeBytes { Data($0) }
        return ConvertedPCM16Buffer(
            pcmData: data,
            frameCount: UInt32(frameCount)
        )
    }

    private func frameLength(at url: URL) throws -> Int64 {
        try AVAudioFile(forReading: url).length
    }

    private func totalFrameLength(_ urls: [URL]) throws -> Int64 {
        try urls.map(frameLength).reduce(0, +)
    }

    private func fileByteCount(_ url: URL) throws -> UInt64 {
        let values = try url.resourceValues(forKeys: [.fileSizeKey])
        return UInt64(try #require(values.fileSize))
    }

    private func placement(
        startFrame: Int64,
        frameCount: Int64
    ) -> AudioPacketPlacement {
        AudioPacketPlacement(
            startFrame: startFrame,
            frameCount: frameCount,
            continuity: .continuous,
            hostDriftFrames: 0
        )
    }

    private func samples(_ urls: [URL]) throws -> [Float] {
        var result: [Float] = []
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let frameCount = AVAudioFrameCount(file.length)
            let buffer = try #require(
                AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: frameCount
                )
            )
            try file.read(into: buffer)
            if let channel = buffer.int16ChannelData?[0] {
                result.append(
                    contentsOf: (0..<Int(buffer.frameLength)).map {
                        Float(channel[$0])
                    }
                )
            } else if let channel = buffer.floatChannelData?[0] {
                result.append(
                    contentsOf: (0..<Int(buffer.frameLength)).map {
                        channel[$0] * Float(Int16.max)
                    }
                )
            } else {
                Issue.record("Unsupported CAF processing format")
            }
        }
        return result
    }

    private func averageSample(_ urls: [URL]) throws -> Double {
        var sum = 0.0
        var sampleCount = 0
        for url in urls {
            let file = try AVAudioFile(forReading: url)
            let frameCount = AVAudioFrameCount(file.length)
            let buffer = try #require(
                AVAudioPCMBuffer(
                    pcmFormat: file.processingFormat,
                    frameCapacity: frameCount
                )
            )
            try file.read(into: buffer)
            if let samples = buffer.int16ChannelData?[0] {
                for index in 0..<Int(buffer.frameLength) {
                    sum += Double(samples[index])
                }
            } else if let samples = buffer.floatChannelData?[0] {
                for index in 0..<Int(buffer.frameLength) {
                    sum += Double(samples[index])
                }
            } else {
                Issue.record("Unsupported CAF processing format")
            }
            sampleCount += Int(buffer.frameLength)
        }
        return sum / Double(sampleCount)
    }
}
