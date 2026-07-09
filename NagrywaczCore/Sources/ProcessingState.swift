public enum ProcessingState:
    String,
    Codable,
    Sendable,
    Equatable,
    Hashable,
    CaseIterable
{
    case pending
    case downloadingModel
    case transcribing
    case diarizing
    case composing
    case exporting
    case paused
    case completed
    case failed
}

public struct ProcessingStateTransition:
    Sendable,
    Equatable,
    Hashable
{
    public let from: ProcessingState
    public let to: ProcessingState

    public init(from: ProcessingState, to: ProcessingState) {
        self.from = from
        self.to = to
    }
}

public enum ProcessingStateTransitionError:
    Error,
    Sendable,
    Equatable
{
    case illegal(from: ProcessingState, to: ProcessingState)
}

public extension ProcessingState {
    static let legalTransitions: Set<ProcessingStateTransition> = [
        .init(from: .pending, to: .downloadingModel),
        .init(from: .downloadingModel, to: .pending),
        .init(from: .pending, to: .transcribing),
        .init(from: .transcribing, to: .diarizing),
        .init(from: .diarizing, to: .composing),
        .init(from: .composing, to: .exporting),
        .init(from: .exporting, to: .completed),
        .init(from: .transcribing, to: .paused),
        .init(from: .diarizing, to: .paused),
        .init(from: .paused, to: .pending),
        .init(from: .transcribing, to: .failed),
        .init(from: .diarizing, to: .failed),
        .init(from: .exporting, to: .failed),
        .init(from: .failed, to: .pending),
    ]

    var allowedNextStates: [ProcessingState] {
        Self.legalTransitions
            .filter { $0.from == self }
            .map(\.to)
            .sorted { $0.rawValue < $1.rawValue }
    }

    func canTransition(to nextState: ProcessingState) -> Bool {
        Self.legalTransitions.contains(
            ProcessingStateTransition(from: self, to: nextState)
        )
    }

    func transitioned(
        to nextState: ProcessingState
    ) throws -> ProcessingState {
        guard canTransition(to: nextState) else {
            throw ProcessingStateTransitionError.illegal(
                from: self,
                to: nextState
            )
        }
        return nextState
    }

    mutating func transition(to nextState: ProcessingState) throws {
        self = try transitioned(to: nextState)
    }
}
