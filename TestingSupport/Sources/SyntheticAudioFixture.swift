import Foundation

public struct SyntheticAudioRecipe: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let sampleRate: Int
    public let channelCount: Int
    public let bitsPerChannel: Int
    public let frameCount: Int
    public let halfPeriodFrames: Int
    public let amplitude: Int
    public let expectedPCMSHA256: String
    public let expectedCAFSHA256: String

    public init(
        schemaVersion: Int,
        sampleRate: Int,
        channelCount: Int,
        bitsPerChannel: Int,
        frameCount: Int,
        halfPeriodFrames: Int,
        amplitude: Int,
        expectedPCMSHA256: String,
        expectedCAFSHA256: String
    ) {
        self.schemaVersion = schemaVersion
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.bitsPerChannel = bitsPerChannel
        self.frameCount = frameCount
        self.halfPeriodFrames = halfPeriodFrames
        self.amplitude = amplitude
        self.expectedPCMSHA256 = expectedPCMSHA256
        self.expectedCAFSHA256 = expectedCAFSHA256
    }
}

public struct SyntheticAudioArtifact: Sendable, Equatable {
    public let pcm: Data
    public let caf: Data

    public init(pcm: Data, caf: Data) {
        self.pcm = pcm
        self.caf = caf
    }
}

public enum SyntheticAudioFixture {
    public static func make(
        from recipe: SyntheticAudioRecipe
    ) -> SyntheticAudioArtifact {
        precondition(recipe.schemaVersion == 1)
        precondition(recipe.channelCount == 1)
        precondition(recipe.bitsPerChannel == 16)
        precondition(recipe.frameCount > 0)
        precondition(recipe.halfPeriodFrames > 0)
        precondition(recipe.amplitude > 0 && recipe.amplitude <= Int(Int16.max))

        var pcm = Data(capacity: recipe.frameCount * 2)
        for frame in 0..<recipe.frameCount {
            let isPositive = (frame / recipe.halfPeriodFrames).isMultiple(of: 2)
            let sample = Int16(isPositive ? recipe.amplitude : -recipe.amplitude)
            let value = UInt16(bitPattern: sample)
            pcm.append(UInt8(truncatingIfNeeded: value))
            pcm.append(UInt8(truncatingIfNeeded: value >> 8))
        }

        return SyntheticAudioArtifact(
            pcm: pcm,
            caf: makeCAF(pcm: pcm, sampleRate: recipe.sampleRate)
        )
    }

    private static func makeCAF(pcm: Data, sampleRate: Int) -> Data {
        var caf = Data()
        caf.appendASCII("caff")
        caf.appendBigEndian(UInt16(1))
        caf.appendBigEndian(UInt16(0))

        caf.appendASCII("desc")
        caf.appendBigEndian(UInt64(32))
        caf.appendBigEndian(Double(sampleRate).bitPattern)
        caf.appendASCII("lpcm")
        caf.appendBigEndian(UInt32(12))
        caf.appendBigEndian(UInt32(2))
        caf.appendBigEndian(UInt32(1))
        caf.appendBigEndian(UInt32(2))
        caf.appendBigEndian(UInt32(1))
        caf.appendBigEndian(UInt32(16))

        caf.appendASCII("data")
        caf.appendBigEndian(UInt64(pcm.count + 4))
        caf.appendBigEndian(UInt32(0))
        caf.append(pcm)
        return caf
    }
}

private extension Data {
    mutating func appendASCII(_ value: String) {
        append(contentsOf: value.utf8)
    }

    mutating func appendBigEndian(_ value: UInt16) {
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value))
    }

    mutating func appendBigEndian(_ value: UInt32) {
        append(UInt8(truncatingIfNeeded: value >> 24))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value))
    }

    mutating func appendBigEndian(_ value: UInt64) {
        append(UInt8(truncatingIfNeeded: value >> 56))
        append(UInt8(truncatingIfNeeded: value >> 48))
        append(UInt8(truncatingIfNeeded: value >> 40))
        append(UInt8(truncatingIfNeeded: value >> 32))
        append(UInt8(truncatingIfNeeded: value >> 24))
        append(UInt8(truncatingIfNeeded: value >> 16))
        append(UInt8(truncatingIfNeeded: value >> 8))
        append(UInt8(truncatingIfNeeded: value))
    }
}
