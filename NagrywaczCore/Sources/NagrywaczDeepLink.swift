import Foundation

public enum NagrywaczDeepLink: Equatable, Sendable {
    case startMeet
    case stop

    public init?(url: URL) {
        guard
            let scheme = url.scheme?.lowercased(),
            ["recorduck", "nagrywacz"].contains(scheme)
        else {
            return nil
        }

        let commandParts = NagrywaczDeepLink.commandParts(from: url)
        switch commandParts {
        case ["start-meet"], ["meet", "start"], ["start", "meet"]:
            self = .startMeet
        case ["stop"]:
            self = .stop
        default:
            return nil
        }
    }

    private static func commandParts(from url: URL) -> [String] {
        var parts: [String] = []
        if let host = url.host(percentEncoded: false), !host.isEmpty {
            parts.append(host)
        }
        parts.append(
            contentsOf: url.pathComponents.filter { component in
                component != "/"
            }
        )
        return parts.map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased()
        }
        .filter { !$0.isEmpty }
    }
}
