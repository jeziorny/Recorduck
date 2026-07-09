import AVFAudio
import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Dual-track audio pipeline")
struct DualTrackAudioPipelineIntegrationTests {
    @Test("Drains microphone and remote ring buffers onto one 16 kHz timeline")
    func drainsBothTracksOntoSharedTimeline() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let microphoneRing = try SPSCAudioRingBuffer(
            slotCount: 4,
            bytesPerSlot: 8_192
        )
        let remoteRing = try SPSCAudioRingBuffer(
            slotCount: 4,
            bytesPerSlot: 8_192
        )
        try writeFloatPacket(
            to: microphoneRing,
            sample: 0.50,
            frameCount: 480,
            framePosition: 0,
            hostTime: 1_000_000
        )
        try writeFloatPacket(
            to: remoteRing,
            sample: -0.50,
            frameCount: 480,
            framePosition: 0,
            hostTime: 1_010_000
        )
        let pipeline = try DualTrackAudioPipeline(
            rootDirectory: root,
            timeline: MonotonicAudioTimeline(
                originHostTime: 1_000_000,
                ticksPerSecond: 1_000_000
            ),
            segmentFrameLimit: 1_600
        )

        let summary = try await pipeline.drain(
            microphone: microphoneRing,
            remote: remoteRing
        )
        let segments = try await pipeline.finalize()

        #expect(summary.microphonePackets == 1)
        #expect(summary.remotePackets == 1)
        #expect(summary.microphoneMetrics.readBufferCount == 1)
        #expect(summary.remoteMetrics.readBufferCount == 1)
        #expect(try totalFrameLength(segments.microphone) == 160)
        #expect(try totalFrameLength(segments.remote) == 320)

        let microphoneSamples = try samples(segments.microphone)
        let remoteSamples = try samples(segments.remote)
        #expect(average(microphoneSamples.dropFirst(8).dropLast(8)) > 0)
        #expect(remoteSamples.prefix(160).allSatisfy { $0 == 0 })
        #expect(average(remoteSamples.suffix(160).dropFirst(8).dropLast(8)) < 0)
    }

    @Test("Reports ring packets that are too large for the drain buffer")
    func reportsOversizedPackets() async throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let microphoneRing = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 32
        )
        let remoteRing = try SPSCAudioRingBuffer(
            slotCount: 2,
            bytesPerSlot: 32
        )
        try writeFloatPacket(
            to: microphoneRing,
            sample: 0.5,
            frameCount: 8,
            framePosition: 0,
            hostTime: 1_000_000
        )
        let pipeline = try DualTrackAudioPipeline(
            rootDirectory: root,
            timeline: MonotonicAudioTimeline(
                originHostTime: 1_000_000,
                ticksPerSecond: 1_000_000
            ),
            drainBufferByteCount: 8
        )

        await #expect(throws: DualTrackAudioPipelineError.packetTooLarge) {
            _ = try await pipeline.drain(
                microphone: microphoneRing,
                remote: remoteRing
            )
        }
    }

    private func writeFloatPacket(
        to ring: SPSCAudioRingBuffer,
        sample: Float,
        frameCount: UInt32,
        framePosition: Int64,
        hostTime: UInt64
    ) throws {
        let samples = [Float](repeating: sample, count: Int(frameCount))
        let metadata = SPSCAudioPacketMetadata(
            sampleRate: 48_000,
            channelCount: 1,
            sampleEncoding: .float32,
            isInterleaved: true,
            frameCount: frameCount,
            framePosition: framePosition,
            hostTime: hostTime
        )
        let result = samples.withUnsafeBytes {
            ring.write(
                from: $0.baseAddress,
                byteCount: $0.count,
                metadata: metadata
            )
        }
        #expect(result == .written)
    }

    private func totalFrameLength(_ urls: [URL]) throws -> Int64 {
        try urls.map { try AVAudioFile(forReading: $0).length }
            .reduce(0, +)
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

    private func average<S: Sequence>(_ samples: S) -> Float
    where S.Element == Float {
        var sum: Float = 0
        var count: Float = 0
        for sample in samples {
            sum += sample
            count += 1
        }
        return count == 0 ? 0 : sum / count
    }
}
