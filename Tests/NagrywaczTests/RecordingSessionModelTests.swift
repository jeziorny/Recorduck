import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Recording session model")
struct RecordingSessionModelTests {
    @Test("Session manifest model survives a deterministic JSON round trip")
    func sessionManifestRoundTrip() throws {
        let session = RecordingSession(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000000101")!,
            state: .queued,
            startedAt: Date(timeIntervalSince1970: 1_788_000_000),
            endedAt: Date(timeIntervalSince1970: 1_788_003_600),
            source: NagrywaczCore.AudioSource(
                id: "conference:chrome",
                bundleIdentifier: "com.google.Chrome",
                displayName: "Google Chrome",
                processObjectIDs: [101, 102],
                processIdentifiers: [2_001, 2_002]
            ),
            microphone: AudioDevice(
                id: "BuiltInMicrophoneDevice",
                displayName: "MacBook Pro Microphone"
            ),
            tracks: [
                .microphonePCM16kMono,
                .remotePCM16kMono,
            ],
            processing: RecordingSession.ProcessingConfiguration(
                locale: "pl-PL",
                preset: .balanced,
                attempt: 0
            )
        )

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(session)

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(RecordingSession.self, from: data)

        #expect(decoded == session)
        #expect(decoded.schemaVersion == 1)
        #expect(decoded.tracks.map(\.kind) == [.microphone, .remote])
        #expect(decoded.tracks.allSatisfy { $0.sampleRate == 16_000 })
        #expect(decoded.tracks.allSatisfy { $0.channelCount == 1 })
        #expect(decoded.tracks.allSatisfy { $0.format == .pcmS16LE })
    }

    @Test("Domain leaf models expose stable identifiers and defaults")
    func domainLeafModelsExposeStableIdentifiersAndDefaults() {
        let source = NagrywaczCore.AudioSource(
            id: "process:42",
            bundleIdentifier: nil,
            displayName: "Nieznane źródło"
        )
        let microphone = AudioDevice(
            deviceUID: "ExternalUSBMic",
            displayName: "USB Microphone"
        )
        let customTrack = AudioTrack(
            kind: .remote,
            directoryName: "remote-custom",
            sampleRate: 16_000,
            channelCount: 1,
            format: .pcmS16LE
        )

        #expect(source.id == "process:42")
        #expect(source.processObjectIDs.isEmpty)
        #expect(source.processIdentifiers.isEmpty)
        #expect(microphone.id == "ExternalUSBMic")
        #expect(customTrack.id == .remote)
        #expect(customTrack.directoryName == "remote-custom")
        #expect(AudioTrack.Kind.allCases == [.microphone, .remote])
        #expect(AudioTrack.Format.pcmS16LE.rawValue == "pcm_s16le")
    }

    @Test("Model presets expose stable processing tradeoffs")
    func modelPresetsExposeStableProcessingTradeoffs() {
        #expect(ModelPreset.allCases == [.lightweight, .balanced, .accurate])
        #expect(ModelPreset.allCases.map(\.isLocal) == [true, true, true])
        #expect(
            ModelPreset.allCases.map(\.expectedMemoryFootprintMegabytes)
                == [256, 768, 1_536]
        )
        #expect(
            ModelPreset.allCases.map(\.displayName)
                == ["Lekki", "Zbalansowany", "Dokładny"]
        )
    }
}
