import CryptoKit
import Foundation
import TestingSupport
import XCTest

final class FixtureCatalogTests: XCTestCase {
    func testCatalogIntegrityAndProvenance() throws {
        let catalogURL = fixturesURL.appendingPathComponent("manifest.json")
        let catalogData = try Data(contentsOf: catalogURL)
        let catalog = try JSONDecoder().decode(
            FixtureCatalog.self,
            from: catalogData
        )

        XCTAssertEqual(catalog.schemaVersion, 1)
        XCTAssertFalse(catalog.entries.isEmpty)

        let expectedKinds: Set<String> = [
            "audioRecipe",
            "xpcPayload",
            "sessionManifest",
            "markdownGolden",
            "jsonGolden",
        ]
        XCTAssertEqual(Set(catalog.entries.map(\.kind)), expectedKinds)

        for entry in catalog.entries {
            XCTAssertEqual(entry.source, "synthetic")
            XCTAssertEqual(entry.license, "CC0-1.0")
            XCTAssertFalse(entry.path.hasPrefix("/"))
            XCTAssertFalse(entry.path.contains(".."))

            let fileURL = fixturesURL.appendingPathComponent(entry.path)
            let data = try Data(contentsOf: fileURL)
            XCTAssertEqual(sha256(data), entry.sha256, entry.path)

            if let text = String(data: data, encoding: .utf8) {
                XCTAssertFalse(text.contains("/Users/"), entry.path)
                XCTAssertFalse(text.localizedCaseInsensitiveContains("meet.google"))
                XCTAssertFalse(text.localizedCaseInsensitiveContains("zoom.us"))
            }
        }
    }

    func testAudioRecipeGeneratesStablePCMAndCAF() throws {
        let recipeData = try Data(
            contentsOf: fixturesURL.appendingPathComponent(
                "audio/square-wave-16khz.json"
            )
        )
        let recipe = try JSONDecoder().decode(
            SyntheticAudioRecipe.self,
            from: recipeData
        )
        let fixture = SyntheticAudioFixture.make(from: recipe)

        XCTAssertEqual(fixture.pcm.count, recipe.frameCount * 2)
        XCTAssertEqual(fixture.caf.prefix(4), Data("caff".utf8))
        XCTAssertEqual(sha256(fixture.pcm), recipe.expectedPCMSHA256)
        XCTAssertEqual(sha256(fixture.caf), recipe.expectedCAFSHA256)
    }

    private var fixturesURL: URL {
        guard let resourcesURL = Bundle(
            for: FixtureCatalogTests.self
        ).resourceURL else {
            fatalError("Integration test resource bundle is missing")
        }
        return resourcesURL.appendingPathComponent(
            "Fixtures/v1",
            isDirectory: true
        )
    }

    private func sha256(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

private struct FixtureCatalog: Decodable {
    let schemaVersion: Int
    let entries: [Entry]

    struct Entry: Decodable {
        let kind: String
        let path: String
        let source: String
        let license: String
        let sha256: String
    }
}
