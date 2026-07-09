import Foundation
import Testing
@testable import NagrywaczAudio
@testable import NagrywaczAudioHAL

@Suite("Audio source resolver")
struct AudioSourceResolverTests {
    @Test("Resolves active Core Audio processes into logical sources")
    func resolvesActiveProcessesIntoLogicalSources() throws {
        let resolver = AudioSourceResolver(
            enumerator: StubSourceProcessEnumerator(
                processes: [
                    process(1, 100, "com.google.Chrome", true),
                    process(2, 101, "com.google.Chrome.helper", true),
                    process(3, 102, "com.spotify.client", false),
                    process(4, 103, "us.zoom.xos", true),
                ]
            )
        )

        let sources = try resolver.resolve()

        #expect(sources.map(\.application) == [.chrome, .zoom])
        #expect(sources[0].processObjectIDs == [1, 2])
        #expect(sources[1].processObjectIDs == [4])
    }

    @Test("Propagates enumeration errors")
    func propagatesEnumerationErrors() {
        let resolver = AudioSourceResolver(
            enumerator: ThrowingSourceProcessEnumerator()
        )

        #expect(throws: SourceResolverTestError.injected) {
            _ = try resolver.resolve()
        }
    }

    private func process(
        _ objectID: UInt32,
        _ pid: Int32,
        _ bundleID: String,
        _ isRunningOutput: Bool
    ) -> AudioHardwareProcess {
        AudioHardwareProcess(
            objectID: objectID,
            pid: pid,
            bundleID: bundleID,
            isRunningOutput: isRunningOutput
        )
    }
}

private struct StubSourceProcessEnumerator:
    AudioHardwareProcessEnumerating,
    Sendable
{
    let storedProcesses: [AudioHardwareProcess]

    init(processes: [AudioHardwareProcess]) {
        storedProcesses = processes
    }

    func processes() throws -> [AudioHardwareProcess] {
        storedProcesses
    }
}

private struct ThrowingSourceProcessEnumerator:
    AudioHardwareProcessEnumerating,
    Sendable
{
    func processes() throws -> [AudioHardwareProcess] {
        throw SourceResolverTestError.injected
    }
}

private enum SourceResolverTestError: Error, Equatable {
    case injected
}
