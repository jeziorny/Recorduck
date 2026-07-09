import CoreAudio
import Testing
@testable import NagrywaczAudioHAL

@Suite("Private process tap description")
struct PrivateProcessTapDescriptionFactoryTests {
    @Test("Builds a private unmuted stereo tap for unique process IDs")
    func buildsExpectedDescription() throws {
        let description = try PrivateProcessTapDescriptionFactory().make(
            processObjectIDs: [42, 7, 42]
        )

        #expect(description.processes == [7, 42])
        #expect(description.isPrivate)
        #expect(description.muteBehavior == .unmuted)
        #expect(!description.isExclusive)
        #expect(description.isMixdown)
        #expect(!description.isMono)
        #expect(description.name == "Recorduck Remote Audio")
    }

    @Test("Rejects an empty process group")
    func rejectsEmptyProcessGroup() {
        #expect(
            throws: PrivateProcessTapDescriptionError.emptyProcessGroup
        ) {
            try PrivateProcessTapDescriptionFactory().make(
                processObjectIDs: []
            )
        }
    }
}
