import CryptoKit
import Foundation

@main
enum FixtureChecksumTool {
    static func main() throws {
        guard CommandLine.arguments.count == 2 else {
            throw FixtureChecksumToolError.missingRecipePath
        }

        let recipeURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let recipe = try JSONDecoder().decode(
            SyntheticAudioRecipe.self,
            from: Data(contentsOf: recipeURL)
        )
        let fixture = SyntheticAudioFixture.make(from: recipe)

        print("pcm \(sha256(fixture.pcm))")
        print("caf \(sha256(fixture.caf))")
    }

    private static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }
            .joined()
    }
}

private enum FixtureChecksumToolError: Error {
    case missingRecipePath
}
