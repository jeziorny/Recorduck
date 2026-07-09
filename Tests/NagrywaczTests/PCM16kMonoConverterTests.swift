import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("PCM 16 kHz mono converter")
struct PCM16kMonoConverterTests {
    @Test(
        "Preserves one-second duration and tone frequency",
        arguments: [44_100.0, 48_000.0]
    )
    func preservesDurationAndFrequency(sourceSampleRate: Double) throws {
        let frameCount = Int(sourceSampleRate)
        let input = makeStereoFloat32(
            sampleRate: sourceSampleRate,
            frameCount: frameCount,
            frequency: 440
        )
        let converter = try PCM16kMonoConverter(
            sourceFormat: PCMStreamFormat(
                sampleRate: sourceSampleRate,
                channelCount: 2,
                sampleEncoding: .float32,
                isInterleaved: false
            )
        )

        let converted = try converter.convert(
            pcmData: input,
            frameCount: UInt32(frameCount)
        )

        #expect(abs(Double(converted.frameCount) / 16_000 - 1) < 0.002)
        #expect(converted.pcmData.count == Int(converted.frameCount) * 2)
        #expect(
            abs(
                measuredFrequency(
                    in: converted.pcmData,
                    frameCount: converted.frameCount
                ) - 440
            ) < 3
        )
    }

    @Test("Downmixes stereo instead of selecting one channel")
    func downmixesStereo() throws {
        let input = makeConstantStereoFloat32(
            left: 0.75,
            right: -0.25,
            frameCount: 480
        )
        let converter = try PCM16kMonoConverter(
            sourceFormat: PCMStreamFormat(
                sampleRate: 48_000,
                channelCount: 2,
                sampleEncoding: .float32,
                isInterleaved: false
            )
        )

        let converted = try converter.convert(
            pcmData: input,
            frameCount: 480
        )
        let samples = int16Samples(from: converted.pcmData)
        let middleSamples = samples.dropFirst(8).dropLast(8)
        let average = middleSamples.reduce(0.0) {
            $0 + Double($1) / Double(middleSamples.count)
        }

        #expect(converted.frameCount > 0)
        #expect(abs(average / Double(Int16.max) - 0.25) < 0.03)
    }

    @Test("Preserves continuity across one hundred input packets")
    func convertsStreamingPackets() throws {
        let sourceSampleRate = 48_000.0
        let framesPerPacket = 480
        let packetCount = 100
        let converter = try PCM16kMonoConverter(
            sourceFormat: PCMStreamFormat(
                sampleRate: sourceSampleRate,
                channelCount: 2,
                sampleEncoding: .float32,
                isInterleaved: false
            )
        )
        var outputData = Data()
        var outputFrameCount: UInt32 = 0

        for packetIndex in 0..<packetCount {
            let input = makeStereoFloat32(
                sampleRate: sourceSampleRate,
                frameCount: framesPerPacket,
                frequency: 440,
                startFrame: packetIndex * framesPerPacket
            )
            let converted = try converter.convert(
                pcmData: input,
                frameCount: UInt32(framesPerPacket)
            )
            outputData.append(converted.pcmData)
            outputFrameCount += converted.frameCount
        }

        #expect(
            abs(Double(outputFrameCount) / 16_000 - 1) < 0.002
        )
        #expect(
            abs(
                measuredFrequency(
                    in: outputData,
                    frameCount: outputFrameCount
                ) - 440
            ) < 3
        )
    }

    @Test("Rejects a byte count inconsistent with the declared frames")
    func rejectsInvalidByteCount() throws {
        let converter = try PCM16kMonoConverter(
            sourceFormat: PCMStreamFormat(
                sampleRate: 48_000,
                channelCount: 1,
                sampleEncoding: .float32,
                isInterleaved: true
            )
        )

        #expect(throws: PCM16kMonoConverterError.invalidInputByteCount) {
            try converter.convert(
                pcmData: Data([0, 1, 2]),
                frameCount: 1
            )
        }
    }

    private func makeStereoFloat32(
        sampleRate: Double,
        frameCount: Int,
        frequency: Double,
        startFrame: Int = 0
    ) -> Data {
        let left = (0..<frameCount).map { frame in
            Float(
                0.5 * sin(
                    2 * .pi * frequency
                        * Double(startFrame + frame) / sampleRate
                )
            )
        }
        let right = [Float](repeating: 0, count: frameCount)
        return noninterleavedData(channels: [left, right])
    }

    private func makeConstantStereoFloat32(
        left: Float,
        right: Float,
        frameCount: Int
    ) -> Data {
        noninterleavedData(
            channels: [
                [Float](repeating: left, count: frameCount),
                [Float](repeating: right, count: frameCount),
            ]
        )
    }

    private func noninterleavedData(channels: [[Float]]) -> Data {
        var data = Data()
        for channel in channels {
            channel.withUnsafeBytes { data.append(contentsOf: $0) }
        }
        return data
    }

    private func int16Samples(from data: Data) -> [Int16] {
        data.withUnsafeBytes {
            Array($0.bindMemory(to: Int16.self))
        }
    }

    private func measuredFrequency(
        in data: Data,
        frameCount: UInt32
    ) -> Double {
        let samples = int16Samples(from: data)
        var positiveCrossings = 0
        for index in 1..<samples.count
        where samples[index - 1] <= 0 && samples[index] > 0 {
            positiveCrossings += 1
        }
        let duration = Double(frameCount) / 16_000
        return Double(positiveCrossings) / duration
    }
}
