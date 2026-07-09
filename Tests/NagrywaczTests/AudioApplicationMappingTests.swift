import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Audio application mapping")
@MainActor
struct AudioApplicationMappingTests {
    @Test("PID metadata enriches the matching HAL process")
    func enrichesProcessFromRunningApplication() {
        let icon = Data([0x89, 0x50, 0x4E, 0x47])
        let provider = StubRunningApplicationSnapshotProvider(
            snapshots: [
                42: RunningApplicationSnapshot(
                    bundleID: "com.google.Chrome.helper.renderer",
                    localizedName: "Google Chrome Helper (Renderer)",
                    iconPNGData: icon
                ),
            ]
        )
        let mapper = NSRunningApplicationMapper(provider: provider)
        let process = AudioHardwareProcess(
            objectID: 7,
            pid: 42,
            bundleID: nil,
            isRunningOutput: true
        )

        let mapped = mapper.map(process)

        #expect(mapped.bundleID == "com.google.Chrome.helper.renderer")
        #expect(mapped.applicationName == "Google Chrome Helper (Renderer)")
        #expect(mapped.applicationIconPNGData == icon)
    }

    @Test("HAL bundle identifier survives when the application has none")
    func preservesHALBundleID() {
        let provider = StubRunningApplicationSnapshotProvider(
            snapshots: [
                9: RunningApplicationSnapshot(
                    bundleID: nil,
                    localizedName: "Audio Test Host",
                    iconPNGData: nil
                ),
            ]
        )
        let process = AudioHardwareProcess(
            objectID: 11,
            pid: 9,
            bundleID: "com.example.AudioTestHost",
            isRunningOutput: true
        )

        let mapped = NSRunningApplicationMapper(provider: provider).map(process)

        #expect(mapped.bundleID == "com.example.AudioTestHost")
        #expect(mapped.applicationName == "Audio Test Host")
    }

    @Test("Known conference source exposes a stable name and mapped icon")
    func carriesMetadataIntoLogicalSource() {
        let icon = Data([1, 2, 3])
        let source = AudioSourceGrouper().group([
            AudioHardwareProcess(
                objectID: 22,
                pid: 100,
                bundleID: "us.zoom.CptHost",
                isRunningOutput: true,
                applicationName: "zoom.us Helper",
                applicationIconPNGData: icon
            ),
        ]).first

        #expect(source?.bundleID == "us.zoom.xos")
        #expect(source?.name == "Zoom")
        #expect(source?.iconPNGData == icon)
    }
}

@MainActor
private struct StubRunningApplicationSnapshotProvider:
    RunningApplicationSnapshotProviding
{
    let snapshots: [Int32: RunningApplicationSnapshot]

    func snapshot(for processID: Int32) -> RunningApplicationSnapshot? {
        snapshots[processID]
    }
}
