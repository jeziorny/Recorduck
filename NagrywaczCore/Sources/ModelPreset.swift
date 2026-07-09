public enum ModelPreset: String, Codable, Sendable, CaseIterable, Equatable {
    case lightweight
    case balanced
    case accurate
}

public extension ModelPreset {
    var isLocal: Bool {
        true
    }

    var expectedMemoryFootprintMegabytes: Int {
        switch self {
        case .lightweight:
            256
        case .balanced:
            768
        case .accurate:
            1_536
        }
    }

    var displayName: String {
        switch self {
        case .lightweight:
            "Lekki"
        case .balanced:
            "Zbalansowany"
        case .accurate:
            "Dokładny"
        }
    }
}
