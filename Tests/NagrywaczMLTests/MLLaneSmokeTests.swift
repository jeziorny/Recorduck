import Foundation
import XCTest

final class MLLaneSmokeTests: XCTestCase {
    func testPinnedFixtureIsAvailableWithoutNetwork() throws {
        let bundle = Bundle(for: MLLaneSmokeTests.self)
        let recipeURL = try XCTUnwrap(
            bundle.url(
                forResource: "square-wave-16khz",
                withExtension: "json",
                subdirectory: "Fixtures/v1/audio"
            )
        )
        let recipeData = try Data(contentsOf: recipeURL)
        let recipeText = try XCTUnwrap(
            String(data: recipeData, encoding: .utf8)
        )

        XCTAssertTrue(recipeText.contains("\"sampleRate\": 16000"))
        XCTAssertFalse(recipeText.contains("PENDING"))
    }
}
