import CoreAudio

public struct PrivateProcessTapDescriptionFactory: Sendable {
    public init() {}

    public func make(
        processObjectIDs: [AudioObjectID]
    ) throws -> CATapDescription {
        let uniqueProcessObjectIDs = Array(Set(processObjectIDs)).sorted()
        guard !uniqueProcessObjectIDs.isEmpty else {
            throw PrivateProcessTapDescriptionError.emptyProcessGroup
        }

        let description = CATapDescription(
            stereoMixdownOfProcesses: uniqueProcessObjectIDs
        )
        description.name = "Recorduck Remote Audio"
        description.isPrivate = true
        description.muteBehavior = .unmuted
        return description
    }
}

public enum PrivateProcessTapDescriptionError:
    Error,
    Sendable,
    Equatable
{
    case emptyProcessGroup
}
