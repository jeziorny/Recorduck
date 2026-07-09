import Darwin
import Dispatch
import Foundation
import Testing
@testable import NagrywaczAudio

@Suite("SPSC audio ring buffer")
struct SPSCAudioRingBufferTests {
    @Test("Rejects invalid preallocation sizes")
    func rejectsInvalidPreallocationSizes() {
        #expect(throws: SPSCAudioRingBufferError.invalidSlotCount) {
            try SPSCAudioRingBuffer(slotCount: 0, bytesPerSlot: 16)
        }
        #expect(throws: SPSCAudioRingBufferError.invalidBytesPerSlot) {
            try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 0)
        }
    }

    @Test("Preserves bytes and timing metadata")
    func preservesPacket() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 16)
        let metadata = packetMetadata(sequence: 7)

        #expect(write([1, 2, 3, 4], metadata: metadata, to: ring) == .written)

        var destination = [UInt8](repeating: 0, count: 16)
        let result = read(from: ring, into: &destination)

        #expect(
            result == .packet(
                metadata: metadata,
                byteCount: 4
            )
        )
        #expect(Array(destination.prefix(4)) == [1, 2, 3, 4])
    }

    @Test("Reports an underrun without consuming a slot")
    func reportsUnderrun() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 8)
        var destination = [UInt8](repeating: 0, count: 8)

        #expect(read(from: ring, into: &destination) == .empty)
        #expect(
            ring.metrics
                == SPSCAudioRingBufferMetrics(
                    writtenBufferCount: 0,
                    readBufferCount: 0,
                    droppedBufferCount: 0,
                    underrunCount: 1,
                    maximumFillCount: 0,
                    currentFillCount: 0
                )
        )
    }

    @Test("Drops writes when full and reports maximum fill")
    func dropsWhenFull() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 8)

        #expect(write([1], metadata: packetMetadata(sequence: 1), to: ring) == .written)
        #expect(write([2], metadata: packetMetadata(sequence: 2), to: ring) == .written)
        #expect(
            write([3], metadata: packetMetadata(sequence: 3), to: ring)
                == .droppedFull
        )

        #expect(ring.metrics.writtenBufferCount == 2)
        #expect(ring.metrics.droppedBufferCount == 1)
        #expect(ring.metrics.maximumFillCount == 2)
        #expect(ring.metrics.currentFillCount == 2)
    }

    @Test("Wrap-around retains FIFO ordering")
    func wrapsAroundInOrder() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 8)
        var destination = [UInt8](repeating: 0, count: 8)

        #expect(write([10], metadata: packetMetadata(sequence: 10), to: ring) == .written)
        #expect(write([20], metadata: packetMetadata(sequence: 20), to: ring) == .written)
        #expect(
            read(from: ring, into: &destination)
                == .packet(
                    metadata: packetMetadata(sequence: 10),
                    byteCount: 1
                )
        )
        #expect(write([30], metadata: packetMetadata(sequence: 30), to: ring) == .written)
        #expect(
            read(from: ring, into: &destination)
                == .packet(
                    metadata: packetMetadata(sequence: 20),
                    byteCount: 1
                )
        )
        #expect(
            read(from: ring, into: &destination)
                == .packet(
                    metadata: packetMetadata(sequence: 30),
                    byteCount: 1
                )
        )
        #expect(Array(destination.prefix(1)) == [30])
    }

    @Test("Drops oversized and invalid packets")
    func dropsPacketsThatCannotFit() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 2)
        let bytes = [UInt8](repeating: 1, count: 3)

        #expect(
            write(bytes, metadata: packetMetadata(sequence: 1), to: ring)
                == .droppedOversized
        )
        #expect(
            ring.write(
                from: nil,
                byteCount: 0,
                metadata: packetMetadata(sequence: 2)
            ) == .droppedInvalidByteCount
        )
        #expect(ring.metrics.droppedBufferCount == 2)
        #expect(ring.metrics.currentFillCount == 0)
    }

    @Test("A small destination does not consume the packet")
    func smallDestinationDoesNotConsumePacket() throws {
        let ring = try SPSCAudioRingBuffer(slotCount: 2, bytesPerSlot: 8)
        #expect(
            write(
                [1, 2, 3, 4],
                metadata: packetMetadata(sequence: 1),
                to: ring
            ) == .written
        )

        var smallDestination = [UInt8](repeating: 0, count: 2)
        #expect(
            read(from: ring, into: &smallDestination)
                == .destinationTooSmall(requiredByteCount: 4)
        )
        #expect(ring.metrics.currentFillCount == 1)
        #expect(ring.metrics.readBufferCount == 0)

        var sufficientDestination = [UInt8](repeating: 0, count: 8)
        #expect(
            read(from: ring, into: &sufficientDestination)
                == .packet(
                    metadata: packetMetadata(sequence: 1),
                    byteCount: 4
                )
        )
        #expect(Array(sufficientDestination.prefix(4)) == [1, 2, 3, 4])
    }

    @Test("Concurrent producer and consumer preserve every sequence number")
    func concurrentProducerAndConsumerPreserveOrder() throws {
        let packetCount = 20_000
        let ring = try SPSCAudioRingBuffer(
            slotCount: 64,
            bytesPerSlot: MemoryLayout<UInt64>.size
        )
        let result = ConcurrentRingTestResult()
        let group = DispatchGroup()
        let start = DispatchSemaphore(value: 0)

        group.enter()
        DispatchQueue(
            label: "pl.jakubjeziorny.Recorduck.RingBufferTests.Producer",
            qos: .userInitiated
        ).async {
            start.wait()
            for sequence in 0..<packetCount {
                var value = UInt64(sequence)
                while withUnsafeBytes(of: &value, { bytes in
                    ring.write(
                        from: bytes.baseAddress,
                        byteCount: bytes.count,
                        metadata: packetMetadata(sequence: sequence)
                    )
                }) != .written {
                    sched_yield()
                }
            }
            group.leave()
        }

        group.enter()
        DispatchQueue(
            label: "pl.jakubjeziorny.Recorduck.RingBufferTests.Consumer",
            qos: .userInitiated
        ).async {
            start.wait()
            for expectedSequence in 0..<packetCount {
                var value: UInt64 = .max
                var readResult: SPSCAudioRingBufferReadResult
                repeat {
                    readResult = withUnsafeMutableBytes(of: &value) { bytes in
                        ring.read(
                            into: bytes.baseAddress,
                            capacity: bytes.count
                        )
                    }
                    if readResult == .empty {
                        sched_yield()
                    }
                } while readResult == .empty

                let expectedMetadata = packetMetadata(
                    sequence: expectedSequence
                )
                guard readResult
                    == .packet(
                        metadata: expectedMetadata,
                        byteCount: MemoryLayout<UInt64>.size
                    ),
                    value == UInt64(expectedSequence)
                else {
                    result.recordFailure(
                        "Expected \(expectedSequence), got \(value), \(readResult)"
                    )
                    break
                }
            }
            group.leave()
        }

        start.signal()
        start.signal()
        #expect(group.wait(timeout: .now() + 10) == .success)
        #expect(result.failure == nil)
        #expect(ring.metrics.writtenBufferCount == UInt64(packetCount))
        #expect(ring.metrics.readBufferCount == UInt64(packetCount))
        #expect(ring.metrics.currentFillCount == 0)
    }

    private func write(
        _ bytes: [UInt8],
        metadata: SPSCAudioPacketMetadata,
        to ring: SPSCAudioRingBuffer
    ) -> SPSCAudioRingBufferWriteResult {
        bytes.withUnsafeBytes {
            ring.write(
                from: $0.baseAddress,
                byteCount: $0.count,
                metadata: metadata
            )
        }
    }

    private func read(
        from ring: SPSCAudioRingBuffer,
        into bytes: inout [UInt8]
    ) -> SPSCAudioRingBufferReadResult {
        bytes.withUnsafeMutableBytes {
            ring.read(into: $0.baseAddress, capacity: $0.count)
        }
    }
}

private func packetMetadata(sequence: Int) -> SPSCAudioPacketMetadata {
    SPSCAudioPacketMetadata(
        sampleRate: 48_000,
        channelCount: 2,
        frameCount: 128,
        framePosition: Int64(sequence),
        hostTime: UInt64(sequence * 100)
    )
}

private final class ConcurrentRingTestResult: @unchecked Sendable {
    private let lock = NSLock()
    private var storedFailure: String?

    var failure: String? {
        lock.withLock { storedFailure }
    }

    func recordFailure(_ message: String) {
        lock.withLock {
            if storedFailure == nil {
                storedFailure = message
            }
        }
    }
}
