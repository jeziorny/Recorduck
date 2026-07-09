import Testing
@testable import NagrywaczAudio

@Suite("Audio source grouping")
struct AudioSourceGroupingTests {
    @Test("Chrome main process and new helpers remain one logical source")
    func groupsChromeHelpers() {
        let grouper = AudioSourceGrouper()
        let initial = grouper.group([
            process(11, 101, "com.google.Chrome"),
            process(12, 102, "com.google.Chrome.helper"),
        ])
        let afterHelperLaunch = grouper.group([
            process(11, 101, "com.google.Chrome"),
            process(12, 102, "com.google.Chrome.helper"),
            process(13, 103, "com.google.Chrome.helper.renderer"),
        ])

        #expect(initial.count == 1)
        #expect(initial[0].application == .chrome)
        #expect(initial[0].processObjectIDs == [11, 12])
        #expect(afterHelperLaunch.count == 1)
        #expect(afterHelperLaunch[0].id == initial[0].id)
        #expect(afterHelperLaunch[0].processObjectIDs == [11, 12, 13])
    }

    @Test(
        "Teams generations and Zoom are grouped separately",
        arguments: [
            (
                ["com.microsoft.teams", "com.microsoft.teams.helper"],
                ConferenceApplication.teams
            ),
            (
                ["com.microsoft.teams2", "com.microsoft.teams2.helper.renderer"],
                ConferenceApplication.teams
            ),
            (
                ["us.zoom.xos", "us.zoom.CptHost"],
                ConferenceApplication.zoom
            ),
        ]
    )
    func groupsKnownConferenceApplications(
        bundleIDs: [String],
        expectedApplication: ConferenceApplication
    ) {
        let processes = bundleIDs.enumerated().map { index, bundleID in
            process(
                UInt32(index + 1),
                Int32(index + 100),
                bundleID
            )
        }

        let sources = AudioSourceGrouper().group(processes)

        #expect(sources.count == 1)
        #expect(sources[0].application == expectedApplication)
        #expect(sources[0].processObjectIDs.count == bundleIDs.count)
    }

    @Test("Unrelated applications are never merged")
    func keepsUnknownApplicationsSeparate() {
        let sources = AudioSourceGrouper().group([
            process(8, 200, "com.example.music"),
            process(7, 201, "com.example.browser"),
            process(6, 202, nil),
        ])

        #expect(sources.count == 3)
        #expect(sources.map(\.processObjectIDs) == [[7], [8], [6]])
    }

    @Test("Processes without active output are excluded")
    func excludesInactiveOutputProcesses() {
        let source = AudioHardwareProcess(
            objectID: 15,
            pid: 300,
            bundleID: "com.google.Chrome",
            isRunningOutput: false
        )

        #expect(AudioSourceGrouper().group([source]).isEmpty)
    }

    private func process(
        _ objectID: UInt32,
        _ pid: Int32,
        _ bundleID: String?
    ) -> AudioHardwareProcess {
        AudioHardwareProcess(
            objectID: objectID,
            pid: pid,
            bundleID: bundleID,
            isRunningOutput: true
        )
    }
}
