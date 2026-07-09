import Foundation

public struct AudioCaptureSmokeResult:
    Codable,
    Equatable,
    Sendable
{
    public let source: String
    public let success: Bool
    public let sampleRate: Double?
    public let channelCount: UInt32?
    public let frameCount: UInt32?
    public let framePosition: Int64?
    public let hostTime: UInt64?
    public let byteCount: Int?
    public let writtenBufferCount: UInt64
    public let readBufferCount: UInt64
    public let droppedBufferCount: UInt64
    public let underrunCount: UInt64
    public let maximumFillCount: UInt64
    public let currentFillCount: UInt64
    public let error: String?

    public static func microphone(
        packet: SPSCAudioPacketMetadata?,
        byteCount: Int?,
        metrics: SPSCAudioRingBufferMetrics,
        error: String? = nil
    ) -> AudioCaptureSmokeResult {
        AudioCaptureSmokeResult(
            source: "microphone",
            packet: packet,
            byteCount: byteCount,
            metrics: metrics,
            error: error
        )
    }

    private init(
        source: String,
        packet: SPSCAudioPacketMetadata?,
        byteCount: Int?,
        metrics: SPSCAudioRingBufferMetrics,
        error: String?
    ) {
        let validPacket: SPSCAudioPacketMetadata?
        let validByteCount: Int?
        if
            let packet,
            let byteCount,
            packet.sampleRate > 0,
            packet.channelCount > 0,
            packet.frameCount > 0,
            packet.hostTime > 0,
            byteCount > 0
        {
            validPacket = packet
            validByteCount = byteCount
        } else {
            validPacket = nil
            validByteCount = nil
        }

        self.source = source
        success = validPacket != nil && error == nil
        sampleRate = validPacket?.sampleRate
        channelCount = validPacket?.channelCount
        frameCount = validPacket?.frameCount
        framePosition = validPacket?.framePosition
        hostTime = validPacket?.hostTime
        self.byteCount = validByteCount
        writtenBufferCount = metrics.writtenBufferCount
        readBufferCount = metrics.readBufferCount
        droppedBufferCount = metrics.droppedBufferCount
        underrunCount = metrics.underrunCount
        maximumFillCount = metrics.maximumFillCount
        currentFillCount = metrics.currentFillCount
        self.error = error
    }
}
