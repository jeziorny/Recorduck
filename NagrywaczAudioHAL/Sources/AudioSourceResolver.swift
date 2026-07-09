import Foundation
import NagrywaczAudio

public struct AudioSourceResolver: Sendable {
    private let enumerator: any AudioHardwareProcessEnumerating
    private let grouper: AudioSourceGrouper

    public init(
        enumerator: any AudioHardwareProcessEnumerating =
            AudioHardwareProcessEnumerator(),
        grouper: AudioSourceGrouper = AudioSourceGrouper()
    ) {
        self.enumerator = enumerator
        self.grouper = grouper
    }

    public func resolve() throws -> [NagrywaczAudio.AudioSource] {
        try grouper.group(enumerator.processes())
    }
}
