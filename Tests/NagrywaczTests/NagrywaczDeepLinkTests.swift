import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Recorduck deep links")
struct NagrywaczDeepLinkTests {
    @Test(
        "Recognizes Meet start URL variants",
        arguments: [
            "recorduck://start-meet",
            "recorduck://meet/start",
            "recorduck://start/meet",
            "recorduck:/start-meet",
            "RECORDUCK://START-MEET",
            "nagrywacz://start-meet",
        ]
    )
    func recognizesStartMeet(urlString: String) throws {
        let url = try #require(URL(string: urlString))

        #expect(NagrywaczDeepLink(url: url) == .startMeet)
    }

    @Test("Recognizes stop URL")
    func recognizesStop() throws {
        let url = try #require(URL(string: "recorduck://stop"))

        #expect(NagrywaczDeepLink(url: url) == .stop)
    }

    @Test(
        "Rejects unsupported or foreign URLs",
        arguments: [
            "https://meet.google.com/abc-defg-hij",
            "recorduck://",
            "recorduck://start",
            "recorduck://meet",
            "recorduck://unknown",
        ]
    )
    func rejectsUnsupportedURLs(urlString: String) throws {
        let url = try #require(URL(string: urlString))

        #expect(NagrywaczDeepLink(url: url) == nil)
    }
}
