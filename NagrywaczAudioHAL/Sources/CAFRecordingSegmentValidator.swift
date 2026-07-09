import AVFAudio
import Foundation
import NagrywaczCore

public struct CAFRecordingSegmentValidator:
    RecordingSegmentValidating,
    Sendable
{
    public init() {}

    public func validate(
        _ segment: RecordingSegment
    ) async throws -> RecordingSegmentValidation {
        do {
            let file = try AVAudioFile(forReading: segment.url)
            guard file.length > 0 else {
                return .invalid(.empty)
            }
            return .valid(frameCount: file.length)
        } catch {
            return .invalid(.unreadable)
        }
    }
}
