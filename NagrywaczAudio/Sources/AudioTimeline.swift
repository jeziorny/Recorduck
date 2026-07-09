public struct MonotonicAudioTimeline: Sendable, Equatable {
    public let originHostTime: UInt64
    public let ticksPerSecond: Double

    public init(
        originHostTime: UInt64,
        ticksPerSecond: Double
    ) throws {
        guard ticksPerSecond.isFinite, ticksPerSecond > 0 else {
            throw MonotonicAudioTimelineError.invalidTicksPerSecond
        }
        self.originHostTime = originHostTime
        self.ticksPerSecond = ticksPerSecond
    }

    public func seconds(at hostTime: UInt64) throws -> Double {
        guard hostTime >= originHostTime else {
            throw MonotonicAudioTimelineError.timestampBeforeOrigin(
                hostTime: hostTime,
                origin: originHostTime
            )
        }
        return Double(hostTime - originHostTime) / ticksPerSecond
    }
}

public enum MonotonicAudioTimelineError: Error, Sendable, Equatable {
    case invalidTicksPerSecond
    case timestampBeforeOrigin(hostTime: UInt64, origin: UInt64)
}

public enum AudioPacketContinuity: Sendable, Equatable {
    case firstPacket
    case continuous
    case gap(frameCount: Int64)
    case overlap(frameCount: Int64)
}

public struct AudioPacketPlacement: Sendable, Equatable {
    public let startFrame: Int64
    public let frameCount: Int64
    public let continuity: AudioPacketContinuity
    public let hostDriftFrames: Int64

    public var endFrame: Int64 {
        startFrame + frameCount
    }

    public init(
        startFrame: Int64,
        frameCount: Int64,
        continuity: AudioPacketContinuity,
        hostDriftFrames: Int64
    ) {
        self.startFrame = startFrame
        self.frameCount = frameCount
        self.continuity = continuity
        self.hostDriftFrames = hostDriftFrames
    }
}

public struct AudioTrackTimeline: Sendable {
    public let timeline: MonotonicAudioTimeline
    public let targetSampleRate: Double
    public let toleranceFrames: Int64

    public private(set) var maximumAbsoluteHostDriftFrames: Int64 = 0

    private var sourceSampleRate: Double?
    private var firstSourceFramePosition: Int64?
    private var firstCanonicalFramePosition: Int64?
    private var previousSourceEndFrame: Int64?
    private var previousCanonicalEndFrame: Int64?

    public init(
        timeline: MonotonicAudioTimeline,
        targetSampleRate: Double,
        toleranceFrames: Int64
    ) throws {
        guard targetSampleRate.isFinite, targetSampleRate > 0 else {
            throw AudioTrackTimelineError.invalidTargetSampleRate
        }
        guard toleranceFrames >= 0 else {
            throw AudioTrackTimelineError.invalidTolerance
        }
        self.timeline = timeline
        self.targetSampleRate = targetSampleRate
        self.toleranceFrames = toleranceFrames
    }

    public mutating func place(
        _ packet: SPSCAudioPacketMetadata
    ) throws -> AudioPacketPlacement {
        try place(packet, explicitOutputFrameCount: nil)
    }

    public mutating func place(
        _ packet: SPSCAudioPacketMetadata,
        outputFrameCount: UInt32
    ) throws -> AudioPacketPlacement {
        try place(
            packet,
            explicitOutputFrameCount: Int64(outputFrameCount)
        )
    }

    private mutating func place(
        _ packet: SPSCAudioPacketMetadata,
        explicitOutputFrameCount: Int64?
    ) throws -> AudioPacketPlacement {
        let sampleRate = packet.sampleRate
        guard sampleRate.isFinite, sampleRate > 0 else {
            throw AudioTrackTimelineError.invalidSampleRate
        }
        guard packet.frameCount > 0 else {
            throw AudioTrackTimelineError.invalidFrameCount
        }
        guard packet.framePosition >= 0 else {
            throw AudioTrackTimelineError.invalidFramePosition
        }
        if let sourceSampleRate, sourceSampleRate != sampleRate {
            throw AudioTrackTimelineError.sampleRateChanged(
                expected: sourceSampleRate,
                actual: sampleRate
            )
        }

        let hostFrame = try canonicalFrame(at: packet.hostTime)
        let outputFrameCount: Int64
        if let explicitOutputFrameCount {
            outputFrameCount = explicitOutputFrameCount
        } else {
            outputFrameCount = try scaleFrames(
                Int64(packet.frameCount),
                sourceSampleRate: sampleRate
            )
        }
        guard outputFrameCount > 0 else {
            throw AudioTrackTimelineError.invalidFrameCount
        }
        let sourceEndFrame = try adding(
            packet.framePosition,
            Int64(packet.frameCount)
        )

        guard
            let firstSourceFramePosition,
            let firstCanonicalFramePosition,
            let previousSourceEndFrame,
            let previousCanonicalEndFrame
        else {
            sourceSampleRate = sampleRate
            self.firstSourceFramePosition = packet.framePosition
            self.firstCanonicalFramePosition = hostFrame
            self.previousSourceEndFrame = sourceEndFrame
            self.previousCanonicalEndFrame = try adding(
                hostFrame,
                outputFrameCount
            )
            return AudioPacketPlacement(
                startFrame: hostFrame,
                frameCount: outputFrameCount,
                continuity: .firstPacket,
                hostDriftFrames: 0
            )
        }

        let sourceOffset = try subtracting(
            packet.framePosition,
            firstSourceFramePosition
        )
        let canonicalOffset = try scaleFrames(
            sourceOffset,
            sourceSampleRate: sampleRate
        )
        let sourceClockStart = try adding(
            firstCanonicalFramePosition,
            canonicalOffset
        )
        let hostDrift = try subtracting(hostFrame, sourceClockStart)
        let absoluteDrift = hostDrift == .min ? .max : abs(hostDrift)

        let sourceDiscontinuity = try subtracting(
            packet.framePosition,
            previousSourceEndFrame
        )
        let canonicalDiscontinuity = try scaleFrames(
            sourceDiscontinuity,
            sourceSampleRate: sampleRate
        )
        let continuity: AudioPacketContinuity
        let startFrame: Int64
        if canonicalDiscontinuity > toleranceFrames {
            continuity = .gap(frameCount: canonicalDiscontinuity)
            startFrame = sourceClockStart
        } else if canonicalDiscontinuity < -toleranceFrames {
            continuity = .overlap(frameCount: -canonicalDiscontinuity)
            startFrame = sourceClockStart
        } else {
            continuity = .continuous
            startFrame = previousCanonicalEndFrame
        }

        self.previousSourceEndFrame = sourceEndFrame
        self.previousCanonicalEndFrame = try adding(
            startFrame,
            outputFrameCount
        )
        maximumAbsoluteHostDriftFrames = max(
            maximumAbsoluteHostDriftFrames,
            absoluteDrift
        )

        return AudioPacketPlacement(
            startFrame: startFrame,
            frameCount: outputFrameCount,
            continuity: continuity,
            hostDriftFrames: hostDrift
        )
    }

    private func canonicalFrame(at hostTime: UInt64) throws -> Int64 {
        let seconds = try timeline.seconds(at: hostTime)
        return try roundedInt64(seconds * targetSampleRate)
    }

    private func scaleFrames(
        _ frameCount: Int64,
        sourceSampleRate: Double
    ) throws -> Int64 {
        try roundedInt64(
            Double(frameCount) * targetSampleRate / sourceSampleRate
        )
    }

    private func roundedInt64(_ value: Double) throws -> Int64 {
        let rounded = value.rounded(.toNearestOrAwayFromZero)
        guard
            rounded.isFinite,
            rounded >= Double(Int64.min),
            rounded < Double(Int64.max)
        else {
            throw AudioTrackTimelineError.arithmeticOverflow
        }
        return Int64(rounded)
    }

    private func adding(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        guard !overflow else {
            throw AudioTrackTimelineError.arithmeticOverflow
        }
        return result
    }

    private func subtracting(_ lhs: Int64, _ rhs: Int64) throws -> Int64 {
        let (result, overflow) = lhs.subtractingReportingOverflow(rhs)
        guard !overflow else {
            throw AudioTrackTimelineError.arithmeticOverflow
        }
        return result
    }
}

public enum AudioTrackTimelineError: Error, Sendable, Equatable {
    case invalidTargetSampleRate
    case invalidTolerance
    case invalidSampleRate
    case invalidFrameCount
    case invalidFramePosition
    case sampleRateChanged(expected: Double, actual: Double)
    case arithmeticOverflow
}
