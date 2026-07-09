public enum RecordingState:
    String,
    Codable,
    Sendable,
    Equatable,
    Hashable,
    CaseIterable
{
    case idle
    case preparing
    case recording
    case finalizing
    case finalizingPartial
    case blocked
    case queued
}

public struct RecordingStateTransition:
    Sendable,
    Equatable,
    Hashable
{
    public let from: RecordingState
    public let to: RecordingState

    public init(from: RecordingState, to: RecordingState) {
        self.from = from
        self.to = to
    }
}

public enum RecordingStateTransitionError:
    Error,
    Sendable,
    Equatable
{
    case illegal(from: RecordingState, to: RecordingState)
}

public extension RecordingState {
    static let legalTransitions: Set<RecordingStateTransition> = [
        .init(from: .idle, to: .preparing),
        .init(from: .preparing, to: .recording),
        .init(from: .preparing, to: .blocked),
        .init(from: .recording, to: .finalizing),
        .init(from: .recording, to: .finalizingPartial),
        .init(from: .finalizing, to: .queued),
        .init(from: .finalizingPartial, to: .queued),
        .init(from: .blocked, to: .idle),
        .init(from: .queued, to: .idle),
    ]

    var allowedNextStates: [RecordingState] {
        Self.legalTransitions
            .filter { $0.from == self }
            .map(\.to)
            .sorted { $0.rawValue < $1.rawValue }
    }

    func canTransition(to nextState: RecordingState) -> Bool {
        Self.legalTransitions.contains(
            RecordingStateTransition(from: self, to: nextState)
        )
    }

    func transitioned(
        to nextState: RecordingState
    ) throws -> RecordingState {
        guard canTransition(to: nextState) else {
            throw RecordingStateTransitionError.illegal(
                from: self,
                to: nextState
            )
        }
        return nextState
    }

    mutating func transition(to nextState: RecordingState) throws {
        self = try transitioned(to: nextState)
    }
}
