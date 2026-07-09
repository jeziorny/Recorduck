import Foundation
import XCTest
@testable import NagrywaczAudio

final class AudioContractSmokeTests: XCTestCase {
    func testCapturedChunkPreservesTimelineMetadata() {
        let chunk = CapturedAudioChunk(
            pcmData: Data([0x00, 0x01, 0x02, 0x03]),
            sampleRate: 48_000,
            channelCount: 2,
            framePosition: 9_600,
            hostTime: 123_456
        )

        XCTAssertEqual(chunk.sampleRate, 48_000)
        XCTAssertEqual(chunk.channelCount, 2)
        XCTAssertEqual(chunk.framePosition, 9_600)
        XCTAssertEqual(chunk.hostTime, 123_456)
        XCTAssertEqual(chunk.pcmData.count, 4)
    }
}
