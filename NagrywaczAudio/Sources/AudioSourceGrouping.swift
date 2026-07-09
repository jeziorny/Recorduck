import Foundation

public struct AudioHardwareProcess: Sendable, Equatable, Hashable {
    public let objectID: UInt32
    public let pid: Int32
    public let bundleID: String?
    public let isRunningOutput: Bool
    public let applicationName: String?
    public let applicationIconPNGData: Data?

    public init(
        objectID: UInt32,
        pid: Int32,
        bundleID: String?,
        isRunningOutput: Bool,
        applicationName: String? = nil,
        applicationIconPNGData: Data? = nil
    ) {
        self.objectID = objectID
        self.pid = pid
        self.bundleID = bundleID
        self.isRunningOutput = isRunningOutput
        self.applicationName = applicationName
        self.applicationIconPNGData = applicationIconPNGData
    }
}

public enum ConferenceApplication: String, Sendable, Equatable, Hashable {
    case chrome
    case teams
    case zoom
    case other
}

public struct AudioSource: Sendable, Equatable, Identifiable {
    public let id: String
    public let application: ConferenceApplication
    public let bundleID: String?
    public let name: String
    public let iconPNGData: Data?
    public let processObjectIDs: [UInt32]
    public let processIDs: [Int32]

    public init(
        id: String,
        application: ConferenceApplication,
        bundleID: String?,
        name: String,
        iconPNGData: Data?,
        processObjectIDs: [UInt32],
        processIDs: [Int32]
    ) {
        self.id = id
        self.application = application
        self.bundleID = bundleID
        self.name = name
        self.iconPNGData = iconPNGData
        self.processObjectIDs = processObjectIDs
        self.processIDs = processIDs
    }
}

public struct AudioSourceGrouper: Sendable {
    public init() {}

    public func group(
        _ processes: [AudioHardwareProcess]
    ) -> [AudioSource] {
        let activeProcesses = processes.filter(\.isRunningOutput)
        let grouped = Dictionary(grouping: activeProcesses, by: groupKey)

        return grouped
            .map { key, processes in
                makeSource(key: key, processes: processes)
            }
            .sorted { lhs, rhs in
                sortKey(for: lhs) < sortKey(for: rhs)
            }
    }

    private func groupKey(for process: AudioHardwareProcess) -> GroupKey {
        guard let bundleID = process.bundleID else {
            return .process(process.pid)
        }

        switch classify(bundleID: bundleID) {
        case .chrome:
            return .conference(.chrome)
        case .teams:
            return .conference(.teams)
        case .zoom:
            return .conference(.zoom)
        case .other:
            return .bundle(bundleID)
        }
    }

    private func classify(bundleID: String) -> ConferenceApplication {
        let normalized = bundleID.lowercased()
        if normalized == "com.google.chrome"
            || normalized.hasPrefix("com.google.chrome.") {
            return .chrome
        }
        if normalized == "com.microsoft.teams"
            || normalized.hasPrefix("com.microsoft.teams.")
            || normalized == "com.microsoft.teams2"
            || normalized.hasPrefix("com.microsoft.teams2.") {
            return .teams
        }
        if normalized == "us.zoom.xos"
            || normalized.hasPrefix("us.zoom.") {
            return .zoom
        }
        return .other
    }

    private func makeSource(
        key: GroupKey,
        processes: [AudioHardwareProcess]
    ) -> AudioSource {
        let sortedProcesses = processes.sorted {
            if $0.objectID == $1.objectID {
                return $0.pid < $1.pid
            }
            return $0.objectID < $1.objectID
        }
        let application: ConferenceApplication
        let bundleID: String?
        let id: String

        switch key {
        case let .conference(conferenceApplication):
            application = conferenceApplication
            bundleID = canonicalBundleID(for: conferenceApplication)
            id = "conference:\(conferenceApplication.rawValue)"
        case let .bundle(processBundleID):
            application = .other
            bundleID = processBundleID
            id = "bundle:\(processBundleID.lowercased())"
        case let .process(pid):
            application = .other
            bundleID = nil
            id = "process:\(pid)"
        }

        return AudioSource(
            id: id,
            application: application,
            bundleID: bundleID,
            name: displayName(
                for: application,
                bundleID: bundleID,
                processes: sortedProcesses
            ),
            iconPNGData: sortedProcesses.lazy
                .compactMap(\.applicationIconPNGData)
                .first,
            processObjectIDs: sortedProcesses.map(\.objectID),
            processIDs: sortedProcesses.map(\.pid)
        )
    }

    private func displayName(
        for application: ConferenceApplication,
        bundleID: String?,
        processes: [AudioHardwareProcess]
    ) -> String {
        switch application {
        case .chrome:
            return "Google Chrome"
        case .teams:
            return "Microsoft Teams"
        case .zoom:
            return "Zoom"
        case .other:
            return processes.lazy.compactMap(\.applicationName).first
                ?? bundleID
                ?? "Nieznane źródło"
        }
    }

    private func canonicalBundleID(
        for application: ConferenceApplication
    ) -> String? {
        switch application {
        case .chrome:
            return "com.google.Chrome"
        case .teams:
            return "com.microsoft.teams2"
        case .zoom:
            return "us.zoom.xos"
        case .other:
            return nil
        }
    }

    private func sortKey(for source: AudioSource) -> String {
        switch source.application {
        case .chrome, .teams, .zoom:
            return "0:\(source.application.rawValue)"
        case .other:
            if let bundleID = source.bundleID {
                return "1:\(bundleID.lowercased())"
            }
            return "2:\(source.id)"
        }
    }

    private enum GroupKey: Hashable {
        case conference(ConferenceApplication)
        case bundle(String)
        case process(Int32)
    }
}
