import AppKit
import Foundation
import NagrywaczAudio

public struct RunningApplicationSnapshot: Sendable, Equatable {
    public let bundleID: String?
    public let localizedName: String?
    public let iconPNGData: Data?

    public init(
        bundleID: String?,
        localizedName: String?,
        iconPNGData: Data?
    ) {
        self.bundleID = bundleID
        self.localizedName = localizedName
        self.iconPNGData = iconPNGData
    }
}

@MainActor
public protocol RunningApplicationSnapshotProviding {
    func snapshot(for processID: Int32) -> RunningApplicationSnapshot?
}

@MainActor
public struct NSRunningApplicationMapper {
    private let provider: any RunningApplicationSnapshotProviding

    public init() {
        provider = SystemRunningApplicationSnapshotProvider()
    }

    public init(provider: any RunningApplicationSnapshotProviding) {
        self.provider = provider
    }

    public func map(
        _ process: NagrywaczAudio.AudioHardwareProcess
    ) -> NagrywaczAudio.AudioHardwareProcess {
        guard let snapshot = provider.snapshot(for: process.pid) else {
            return process
        }

        return NagrywaczAudio.AudioHardwareProcess(
            objectID: process.objectID,
            pid: process.pid,
            bundleID: snapshot.bundleID ?? process.bundleID,
            isRunningOutput: process.isRunningOutput,
            applicationName: snapshot.localizedName,
            applicationIconPNGData: snapshot.iconPNGData
        )
    }

    public func map(
        _ processes: [NagrywaczAudio.AudioHardwareProcess]
    ) -> [NagrywaczAudio.AudioHardwareProcess] {
        processes.map(map)
    }
}

@MainActor
public struct SystemRunningApplicationSnapshotProvider:
    RunningApplicationSnapshotProviding
{
    public init() {}

    public func snapshot(
        for processID: Int32
    ) -> RunningApplicationSnapshot? {
        guard let application = NSRunningApplication(
            processIdentifier: processID
        ) else {
            return nil
        }

        return RunningApplicationSnapshot(
            bundleID: application.bundleIdentifier,
            localizedName: application.localizedName,
            iconPNGData: pngData(for: application.icon)
        )
    }

    private func pngData(for icon: NSImage?) -> Data? {
        guard
            let tiffData = icon?.tiffRepresentation,
            let representation = NSBitmapImageRep(data: tiffData)
        else {
            return nil
        }
        return representation.representation(
            using: .png,
            properties: [:]
        )
    }
}
