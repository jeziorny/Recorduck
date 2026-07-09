import AVFAudio
import CryptoKit
import Foundation
import XCTest

final class PolishBenchmarkFixtureTests: XCTestCase {
    func testCatalogHasLicensedCoverageAndCanonicalAudio() throws {
        let catalogURL = fixtureDirectory.appendingPathComponent(
            "manifest.json"
        )
        let catalogData = try Data(contentsOf: catalogURL)
        let catalog = try JSONDecoder().decode(
            PolishBenchmarkCatalog.self,
            from: catalogData
        )

        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertEqual(catalog.language, "pl")
        XCTAssertEqual(catalog.source.license, "CC-BY-4.0")
        XCTAssertEqual(
            catalog.source.revision,
            "70bb2e84b976b7e960aa89f1c648e09c59f894dd"
        )
        XCTAssertEqual(catalog.entries.count, 10)
        XCTAssertEqual(catalog.audioFormat.sampleRate, 16_000)
        XCTAssertEqual(catalog.audioFormat.channels, 1)
        XCTAssertEqual(catalog.audioFormat.sampleFormat, "signedInt16")

        let requiredScenarios: Set<String> = [
            "clean",
            "oneToOne",
            "multiSpeaker",
            "overlap",
            "noise",
            "englishNames",
            "lowVolume",
            "telephoneBand",
        ]
        XCTAssertTrue(
            requiredScenarios.isSubset(
                of: Set(catalog.entries.flatMap(\.scenarios))
            )
        )

        for entry in catalog.entries {
            XCTAssertFalse(entry.file.hasPrefix("/"))
            XCTAssertFalse(entry.file.contains(".."))
            XCTAssertFalse(entry.speakers.isEmpty)

            let fileURL = fixtureDirectory.appendingPathComponent(
                entry.file
            )
            let data = try Data(contentsOf: fileURL)
            XCTAssertEqual(sha256(data), entry.sha256, entry.file)

            let file = try AVAudioFile(forReading: fileURL)
            XCTAssertEqual(file.fileFormat.sampleRate, 16_000)
            XCTAssertEqual(file.fileFormat.channelCount, 1)
            XCTAssertEqual(
                file.fileFormat.commonFormat,
                .pcmFormatInt16
            )
            XCTAssertEqual(
                Double(file.length) / 16_000,
                entry.durationSeconds,
                accuracy: 1.0 / 16_000
            )

            for speaker in entry.speakers {
                XCTAssertFalse(speaker.id.isEmpty)
                XCTAssertGreaterThanOrEqual(speaker.startSeconds, 0)
                XCTAssertGreaterThan(
                    speaker.endSeconds,
                    speaker.startSeconds
                )
                XCTAssertLessThanOrEqual(
                    speaker.endSeconds,
                    entry.durationSeconds + 1.0 / 16_000
                )
                XCTAssertNotNil(
                    catalog.transcripts[speaker.transcriptID]
                )
            }
        }
    }

    func testOverlapAndNamesExpectationsAreExplicit() throws {
        let catalog = try loadCatalog()
        let overlapEntries = catalog.entries.filter {
            $0.scenarios.contains("overlap")
        }
        XCTAssertFalse(overlapEntries.isEmpty)
        XCTAssertTrue(
            overlapEntries.allSatisfy {
                hasOverlappingSpeakers($0.speakers)
            }
        )

        let namesEntries = catalog.entries.filter {
            $0.scenarios.contains("englishNames")
        }
        XCTAssertFalse(namesEntries.isEmpty)
        for entry in namesEntries {
            let expectedText = entry.speakers.compactMap {
                catalog.transcripts[$0.transcriptID]
            }
            XCTAssertTrue(expectedText.contains { $0.contains("Busha") })
            XCTAssertTrue(
                expectedText.contains { $0.contains("Gordon Johndroe") }
            )
        }
    }

    func testAttributionIsPresentAndContainsNoPrivatePath() throws {
        let catalog = try loadCatalog()
        let attributionURL = fixtureDirectory.appendingPathComponent(
            catalog.source.attributionFile
        )
        let attribution = try String(
            contentsOf: attributionURL,
            encoding: .utf8
        )

        XCTAssertTrue(attribution.contains(catalog.source.revision))
        XCTAssertTrue(attribution.contains("CC BY 4.0"))
        XCTAssertFalse(attribution.contains("/Users/"))
    }

    private func loadCatalog() throws -> PolishBenchmarkCatalog {
        try JSONDecoder().decode(
            PolishBenchmarkCatalog.self,
            from: Data(
                contentsOf: fixtureDirectory.appendingPathComponent(
                    "manifest.json"
                )
            )
        )
    }

    private func hasOverlappingSpeakers(
        _ speakers: [PolishBenchmarkCatalog.Speaker]
    ) -> Bool {
        for firstIndex in speakers.indices {
            for secondIndex in speakers.indices
            where secondIndex > firstIndex {
                let first = speakers[firstIndex]
                let second = speakers[secondIndex]
                if
                    max(first.startSeconds, second.startSeconds)
                        < min(first.endSeconds, second.endSeconds)
                {
                    return true
                }
            }
        }
        return false
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private var fixtureDirectory: URL {
        guard let resourcesURL = Bundle(
            for: PolishBenchmarkFixtureTests.self
        ).resourceURL else {
            fatalError("Integration test resource bundle is missing")
        }
        return resourcesURL.appendingPathComponent(
            "Fixtures/v1/benchmark/pl",
            isDirectory: true
        )
    }
}

private struct PolishBenchmarkCatalog: Decodable {
    let schemaVersion: Int
    let language: String
    let audioFormat: AudioFormat
    let source: Source
    let transcripts: [String: String]
    let entries: [Entry]

    struct AudioFormat: Decodable {
        let sampleRate: Double
        let channels: Int
        let sampleFormat: String
    }

    struct Source: Decodable {
        let revision: String
        let license: String
        let attributionFile: String
    }

    struct Entry: Decodable {
        let file: String
        let scenarios: [String]
        let durationSeconds: Double
        let sha256: String
        let speakers: [Speaker]
    }

    struct Speaker: Decodable {
        let id: String
        let startSeconds: Double
        let endSeconds: Double
        let transcriptID: String
    }
}
