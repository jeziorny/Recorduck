import Foundation
import os

public enum SPSCAudioRingBufferError: Error, Equatable {
    case invalidSlotCount
    case invalidBytesPerSlot
    case allocationFailed
    case atomicsNotLockFree
}

public struct SPSCAudioPacketMetadata: Sendable, Equatable {
    public let streamFormat: PCMStreamFormat
    public let frameCount: UInt32
    public let framePosition: Int64
    public let hostTime: UInt64

    public var sampleRate: Double {
        streamFormat.sampleRate
    }

    public var channelCount: UInt32 {
        streamFormat.channelCount
    }

    public init(
        sampleRate: Double,
        channelCount: UInt32,
        sampleEncoding: PCMSampleEncoding = .float32,
        isInterleaved: Bool = true,
        frameCount: UInt32,
        framePosition: Int64,
        hostTime: UInt64
    ) {
        streamFormat = PCMStreamFormat(
            sampleRate: sampleRate,
            channelCount: channelCount,
            sampleEncoding: sampleEncoding,
            isInterleaved: isInterleaved
        )
        self.frameCount = frameCount
        self.framePosition = framePosition
        self.hostTime = hostTime
    }

    public init(
        streamFormat: PCMStreamFormat,
        frameCount: UInt32,
        framePosition: Int64,
        hostTime: UInt64
    ) {
        self.streamFormat = streamFormat
        self.frameCount = frameCount
        self.framePosition = framePosition
        self.hostTime = hostTime
    }
}

public enum SPSCAudioRingBufferWriteResult: Sendable, Equatable {
    case written
    case droppedFull
    case droppedOversized
    case droppedInvalidByteCount
    case droppedInvalidMetadata
}

public enum SPSCAudioRingBufferReadResult: Sendable, Equatable {
    case packet(metadata: SPSCAudioPacketMetadata, byteCount: Int)
    case empty
    case destinationTooSmall(requiredByteCount: Int)
    case invalidDestination
}

public struct SPSCAudioRingBufferMetrics: Sendable, Equatable {
    public let writtenBufferCount: UInt64
    public let readBufferCount: UInt64
    public let droppedBufferCount: UInt64
    public let underrunCount: UInt64
    public let maximumFillCount: UInt64
    public let currentFillCount: UInt64

    public init(
        writtenBufferCount: UInt64,
        readBufferCount: UInt64,
        droppedBufferCount: UInt64,
        underrunCount: UInt64,
        maximumFillCount: UInt64,
        currentFillCount: UInt64
    ) {
        self.writtenBufferCount = writtenBufferCount
        self.readBufferCount = readBufferCount
        self.droppedBufferCount = droppedBufferCount
        self.underrunCount = underrunCount
        self.maximumFillCount = maximumFillCount
        self.currentFillCount = currentFillCount
    }
}

public final class SPSCAudioRingBuffer: @unchecked Sendable {
    public let slotCount: Int
    public let bytesPerSlot: Int

    private let byteStorage: UnsafeMutableRawPointer
    private let packetStorage: UnsafeMutablePointer<StoredPacket>
    private let writeIndex: OpaquePointer
    private let readIndex: OpaquePointer
    private let droppedBufferCount: OpaquePointer
    private let underrunCount: OpaquePointer
    private let maximumFillCount: OpaquePointer

    public init(slotCount: Int, bytesPerSlot: Int) throws {
        guard slotCount > 0 else {
            throw SPSCAudioRingBufferError.invalidSlotCount
        }
        guard bytesPerSlot > 0 else {
            throw SPSCAudioRingBufferError.invalidBytesPerSlot
        }
        let (totalByteCount, overflow) = slotCount.multipliedReportingOverflow(
            by: bytesPerSlot
        )
        guard !overflow else {
            throw SPSCAudioRingBufferError.allocationFailed
        }

        var allocatedAtomics: [OpaquePointer] = []
        func allocateAtomic() throws -> OpaquePointer {
            guard let atomic = NJAtomicUInt64Create(0) else {
                throw SPSCAudioRingBufferError.allocationFailed
            }
            allocatedAtomics.append(atomic)
            return atomic
        }

        let allocatedWriteIndex: OpaquePointer
        let allocatedReadIndex: OpaquePointer
        let allocatedDroppedBufferCount: OpaquePointer
        let allocatedUnderrunCount: OpaquePointer
        let allocatedMaximumFillCount: OpaquePointer
        do {
            allocatedWriteIndex = try allocateAtomic()
            allocatedReadIndex = try allocateAtomic()
            allocatedDroppedBufferCount = try allocateAtomic()
            allocatedUnderrunCount = try allocateAtomic()
            allocatedMaximumFillCount = try allocateAtomic()
            guard
                allocatedAtomics.allSatisfy({
                    NJAtomicUInt64IsLockFree($0)
                })
            else {
                throw SPSCAudioRingBufferError.atomicsNotLockFree
            }
        } catch {
            allocatedAtomics.forEach(NJAtomicUInt64Destroy)
            throw error
        }

        self.slotCount = slotCount
        self.bytesPerSlot = bytesPerSlot
        writeIndex = allocatedWriteIndex
        readIndex = allocatedReadIndex
        droppedBufferCount = allocatedDroppedBufferCount
        underrunCount = allocatedUnderrunCount
        maximumFillCount = allocatedMaximumFillCount
        byteStorage = UnsafeMutableRawPointer.allocate(
            byteCount: totalByteCount,
            alignment: MemoryLayout<UInt64>.alignment
        )
        packetStorage = UnsafeMutablePointer<StoredPacket>.allocate(
            capacity: slotCount
        )
        packetStorage.initialize(
            repeating: StoredPacket(
                sampleRate: 0,
                channelCount: 0,
                sampleEncoding: .float32,
                isInterleaved: true,
                frameCount: 0,
                framePosition: 0,
                hostTime: 0,
                byteCount: 0
            ),
            count: slotCount
        )
    }

    deinit {
        packetStorage.deinitialize(count: slotCount)
        packetStorage.deallocate()
        byteStorage.deallocate()
        NJAtomicUInt64Destroy(writeIndex)
        NJAtomicUInt64Destroy(readIndex)
        NJAtomicUInt64Destroy(droppedBufferCount)
        NJAtomicUInt64Destroy(underrunCount)
        NJAtomicUInt64Destroy(maximumFillCount)
    }

    public func write(
        from source: UnsafeRawPointer?,
        byteCount: Int,
        metadata: SPSCAudioPacketMetadata
    ) -> SPSCAudioRingBufferWriteResult {
        guard byteCount > 0, let source else {
            NJAtomicUInt64FetchAddRelaxed(droppedBufferCount, 1)
            return .droppedInvalidByteCount
        }
        return write(
            byteCount: byteCount,
            metadata: metadata
        ) {
            $0.copyMemory(from: source, byteCount: byteCount)
        }
    }

    @inline(__always)
    public func write(
        byteCount: Int,
        metadata: SPSCAudioPacketMetadata,
        copyingWith copy: (UnsafeMutableRawPointer) -> Void
    ) -> SPSCAudioRingBufferWriteResult {
        guard byteCount > 0 else {
            NJAtomicUInt64FetchAddRelaxed(droppedBufferCount, 1)
            return .droppedInvalidByteCount
        }
        guard byteCount <= bytesPerSlot else {
            NJAtomicUInt64FetchAddRelaxed(droppedBufferCount, 1)
            return .droppedOversized
        }

        let producerIndex = NJAtomicUInt64LoadRelaxed(writeIndex)
        let consumerIndex = NJAtomicUInt64LoadAcquire(readIndex)
        let fillCount = producerIndex &- consumerIndex
        guard fillCount < UInt64(slotCount) else {
            NJAtomicUInt64FetchAddRelaxed(droppedBufferCount, 1)
            return .droppedFull
        }

        let slot = Int(producerIndex % UInt64(slotCount))
        copy(byteStorage.advanced(by: slot * bytesPerSlot))
        packetStorage[slot] = StoredPacket(
            sampleRate: metadata.sampleRate,
            channelCount: metadata.channelCount,
            sampleEncoding: metadata.streamFormat.sampleEncoding,
            isInterleaved: metadata.streamFormat.isInterleaved,
            frameCount: metadata.frameCount,
            framePosition: metadata.framePosition,
            hostTime: metadata.hostTime,
            byteCount: byteCount
        )

        let nextProducerIndex = producerIndex &+ 1
        NJAtomicUInt64StoreRelease(writeIndex, nextProducerIndex)
        NJAtomicUInt64UpdateMaximumRelaxed(
            maximumFillCount,
            fillCount &+ 1
        )
        return .written
    }

    @inline(__always)
    @discardableResult
    public func recordInvalidMetadataDrop()
        -> SPSCAudioRingBufferWriteResult
    {
        NJAtomicUInt64FetchAddRelaxed(droppedBufferCount, 1)
        return .droppedInvalidMetadata
    }

    public func read(
        into destination: UnsafeMutableRawPointer?,
        capacity: Int
    ) -> SPSCAudioRingBufferReadResult {
        let consumerIndex = NJAtomicUInt64LoadRelaxed(readIndex)
        let producerIndex = NJAtomicUInt64LoadAcquire(writeIndex)
        guard consumerIndex != producerIndex else {
            NJAtomicUInt64FetchAddRelaxed(underrunCount, 1)
            return .empty
        }

        let slot = Int(consumerIndex % UInt64(slotCount))
        let packet = packetStorage[slot]
        guard capacity >= packet.byteCount else {
            return .destinationTooSmall(
                requiredByteCount: packet.byteCount
            )
        }
        guard let destination else {
            return .invalidDestination
        }

        destination.copyMemory(
            from: byteStorage.advanced(by: slot * bytesPerSlot),
            byteCount: packet.byteCount
        )
        NJAtomicUInt64StoreRelease(readIndex, consumerIndex &+ 1)

        return .packet(
            metadata: SPSCAudioPacketMetadata(
                sampleRate: packet.sampleRate,
                channelCount: packet.channelCount,
                sampleEncoding: packet.sampleEncoding,
                isInterleaved: packet.isInterleaved,
                frameCount: packet.frameCount,
                framePosition: packet.framePosition,
                hostTime: packet.hostTime
            ),
            byteCount: packet.byteCount
        )
    }

    public var metrics: SPSCAudioRingBufferMetrics {
        let producerIndex = NJAtomicUInt64LoadAcquire(writeIndex)
        let consumerIndex = NJAtomicUInt64LoadAcquire(readIndex)
        return SPSCAudioRingBufferMetrics(
            writtenBufferCount: producerIndex,
            readBufferCount: consumerIndex,
            droppedBufferCount: NJAtomicUInt64LoadRelaxed(
                droppedBufferCount
            ),
            underrunCount: NJAtomicUInt64LoadRelaxed(underrunCount),
            maximumFillCount: NJAtomicUInt64LoadRelaxed(maximumFillCount),
            currentFillCount: producerIndex &- consumerIndex
        )
    }

    public func emitMetricsSignpost(
        log: OSLog,
        name: StaticString = "Audio Ring Buffer Metrics"
    ) {
        let metrics = metrics
        os_signpost(
            .event,
            log: log,
            name: name,
            "written=%{public}llu read=%{public}llu dropped=%{public}llu underruns=%{public}llu max_fill=%{public}llu current_fill=%{public}llu",
            metrics.writtenBufferCount,
            metrics.readBufferCount,
            metrics.droppedBufferCount,
            metrics.underrunCount,
            metrics.maximumFillCount,
            metrics.currentFillCount
        )
    }
}

private struct StoredPacket {
    let sampleRate: Double
    let channelCount: UInt32
    let sampleEncoding: PCMSampleEncoding
    let isInterleaved: Bool
    let frameCount: UInt32
    let framePosition: Int64
    let hostTime: UInt64
    let byteCount: Int
}
