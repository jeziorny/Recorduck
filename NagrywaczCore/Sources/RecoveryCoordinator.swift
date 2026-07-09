import Foundation

public struct RecoveryCoordinator: Sendable {
    private let sessionStore: any SessionStoring
    private let segmentCatalog: (any RecordingSegmentCataloging)?
    private let segmentValidator: (any RecordingSegmentValidating)?

    public init(
        sessionStore: any SessionStoring,
        segmentCatalog: (any RecordingSegmentCataloging)? = nil,
        segmentValidator: (any RecordingSegmentValidating)? = nil
    ) {
        self.sessionStore = sessionStore
        self.segmentCatalog = segmentCatalog
        self.segmentValidator = segmentValidator
    }

    public func scan() async throws -> RecoveryScanResult {
        let sessions = try await sessionStore.recoverableSessions()
        var decisions: [RecoveryDecision] = []
        decisions.reserveCapacity(sessions.count)
        for session in sessions {
            decisions.append(try await decision(for: session))
        }
        return RecoveryScanResult(decisions: decisions)
    }

    private func decision(
        for session: RecordingSession
    ) async throws -> RecoveryDecision {
        var outcome = RecoveryOutcome(state: session.state)
        var segmentRecovery = RecordingSegmentRecovery.empty

        if case let .recover(action) = outcome,
           let segmentCatalog,
           let segmentValidator
        {
            segmentRecovery = try await validateSegments(
                for: session,
                segmentCatalog: segmentCatalog,
                segmentValidator: segmentValidator
            )
            if segmentRecovery.hasCorruptClosedSegment {
                outcome = .cannotRecover(.corruptClosedSegment)
            } else if !segmentRecovery.discardedSegments.isEmpty {
                outcome = .recover(action.partialized)
            }
        }

        return RecoveryDecision(
            session: session,
            outcome: outcome,
            validSegments: segmentRecovery.validSegments,
            discardedSegments: segmentRecovery.discardedSegments
        )
    }

    private func validateSegments(
        for session: RecordingSession,
        segmentCatalog: any RecordingSegmentCataloging,
        segmentValidator: any RecordingSegmentValidating
    ) async throws -> RecordingSegmentRecovery {
        let segments = try await segmentCatalog.segments(for: session)
            .sortedForRecovery()
        var validSegments: [ValidatedRecordingSegment] = []
        var discardedSegments: [DiscardedRecordingSegment] = []
        var hasCorruptClosedSegment = false

        for track in AudioTrack.Kind.allCases {
            let trackSegments = segments.filter { $0.track == track }
            for offset in trackSegments.indices {
                let segment = trackSegments[offset]
                switch try await segmentValidator.validate(segment) {
                case let .valid(frameCount):
                    validSegments.append(
                        ValidatedRecordingSegment(
                            segment: segment,
                            frameCount: frameCount
                        )
                    )
                case let .invalid(reason):
                    discardedSegments.append(
                        DiscardedRecordingSegment(
                            segment: segment,
                            reason: reason
                        )
                    )
                    if offset != trackSegments.indices.last {
                        hasCorruptClosedSegment = true
                    }
                }
            }
        }

        return RecordingSegmentRecovery(
            validSegments: validSegments,
            discardedSegments: discardedSegments,
            hasCorruptClosedSegment: hasCorruptClosedSegment
        )
    }
}

public protocol RecordingSegmentCataloging: Sendable {
    func segments(for session: RecordingSession) async throws -> [RecordingSegment]
}

public protocol RecordingSegmentValidating: Sendable {
    func validate(
        _ segment: RecordingSegment
    ) async throws -> RecordingSegmentValidation
}

public struct RecordingSegment:
    Sendable,
    Equatable,
    Identifiable
{
    public var id: String {
        "\(track.rawValue)-\(index)-\(url.path)"
    }

    public let track: AudioTrack.Kind
    public let index: Int
    public let url: URL

    public init(
        track: AudioTrack.Kind,
        index: Int,
        url: URL
    ) {
        self.track = track
        self.index = index
        self.url = url
    }
}

public enum RecordingSegmentValidation:
    Sendable,
    Equatable
{
    case valid(frameCount: Int64)
    case invalid(RecordingSegmentInvalidReason)
}

public enum RecordingSegmentInvalidReason:
    String,
    Codable,
    Sendable,
    Equatable
{
    case unreadable
    case empty
}

public struct ValidatedRecordingSegment:
    Sendable,
    Equatable
{
    public let segment: RecordingSegment
    public let frameCount: Int64

    public init(
        segment: RecordingSegment,
        frameCount: Int64
    ) {
        self.segment = segment
        self.frameCount = frameCount
    }
}

public struct DiscardedRecordingSegment:
    Sendable,
    Equatable
{
    public let segment: RecordingSegment
    public let reason: RecordingSegmentInvalidReason

    public init(
        segment: RecordingSegment,
        reason: RecordingSegmentInvalidReason
    ) {
        self.segment = segment
        self.reason = reason
    }
}

public struct RecoveryScanResult:
    Sendable,
    Equatable
{
    public let decisions: [RecoveryDecision]

    public init(decisions: [RecoveryDecision]) {
        self.decisions = decisions
    }

    public var recoverable: [RecoverableSession] {
        decisions.compactMap(\.recoverable)
    }

    public var unrecoverable: [UnrecoverableSession] {
        decisions.compactMap(\.unrecoverable)
    }
}

public struct RecoveryDecision:
    Sendable,
    Equatable
{
    public let session: RecordingSession
    public let outcome: RecoveryOutcome
    public let validSegments: [ValidatedRecordingSegment]
    public let discardedSegments: [DiscardedRecordingSegment]

    public init(
        session: RecordingSession,
        outcome: RecoveryOutcome,
        validSegments: [ValidatedRecordingSegment] = [],
        discardedSegments: [DiscardedRecordingSegment] = []
    ) {
        self.session = session
        self.outcome = outcome
        self.validSegments = validSegments
        self.discardedSegments = discardedSegments
    }

    init(session: RecordingSession) {
        self.session = session
        outcome = RecoveryOutcome(state: session.state)
        validSegments = []
        discardedSegments = []
    }

    public var recoverable: RecoverableSession? {
        guard case let .recover(action) = outcome else {
            return nil
        }
        return RecoverableSession(
            session: session,
            action: action,
            validSegments: validSegments,
            discardedSegments: discardedSegments
        )
    }

    public var unrecoverable: UnrecoverableSession? {
        guard case let .cannotRecover(reason) = outcome else {
            return nil
        }
        return UnrecoverableSession(
            session: session,
            reason: reason,
            validSegments: validSegments,
            discardedSegments: discardedSegments
        )
    }
}

public enum RecoveryOutcome:
    Sendable,
    Equatable
{
    case recover(RecoveryAction)
    case cannotRecover(RecoveryRejectionReason)

    init(state: RecordingState) {
        switch state {
        case .recording:
            self = .recover(.finalizeAsPartial)
        case .finalizing:
            self = .recover(.resumeFinalization)
        case .finalizingPartial:
            self = .recover(.resumePartialFinalization)
        case .queued:
            self = .recover(.resumeProcessing)
        case .idle:
            self = .cannotRecover(.notInterrupted)
        case .preparing:
            self = .cannotRecover(.interruptedBeforeRecordingStarted)
        case .blocked:
            self = .cannotRecover(.blockedBeforeRecordingStarted)
        }
    }
}

public enum RecoveryAction:
    String,
    Codable,
    Sendable,
    Equatable
{
    case finalizeAsPartial
    case resumeFinalization
    case resumePartialFinalization
    case resumeProcessing
}

private extension RecoveryAction {
    var partialized: RecoveryAction {
        switch self {
        case .finalizeAsPartial, .resumePartialFinalization:
            self
        case .resumeFinalization, .resumeProcessing:
            .resumePartialFinalization
        }
    }
}

public enum RecoveryRejectionReason:
    String,
    Codable,
    Sendable,
    Equatable
{
    case notInterrupted
    case interruptedBeforeRecordingStarted
    case blockedBeforeRecordingStarted
    case corruptClosedSegment
}

public struct RecoverableSession:
    Sendable,
    Equatable
{
    public let session: RecordingSession
    public let action: RecoveryAction
    public let validSegments: [ValidatedRecordingSegment]
    public let discardedSegments: [DiscardedRecordingSegment]

    public init(
        session: RecordingSession,
        action: RecoveryAction,
        validSegments: [ValidatedRecordingSegment] = [],
        discardedSegments: [DiscardedRecordingSegment] = []
    ) {
        self.session = session
        self.action = action
        self.validSegments = validSegments
        self.discardedSegments = discardedSegments
    }
}

public struct UnrecoverableSession:
    Sendable,
    Equatable
{
    public let session: RecordingSession
    public let reason: RecoveryRejectionReason
    public let validSegments: [ValidatedRecordingSegment]
    public let discardedSegments: [DiscardedRecordingSegment]

    public init(
        session: RecordingSession,
        reason: RecoveryRejectionReason,
        validSegments: [ValidatedRecordingSegment] = [],
        discardedSegments: [DiscardedRecordingSegment] = []
    ) {
        self.session = session
        self.reason = reason
        self.validSegments = validSegments
        self.discardedSegments = discardedSegments
    }
}

private struct RecordingSegmentRecovery {
    static let empty = RecordingSegmentRecovery(
        validSegments: [],
        discardedSegments: [],
        hasCorruptClosedSegment: false
    )

    let validSegments: [ValidatedRecordingSegment]
    let discardedSegments: [DiscardedRecordingSegment]
    let hasCorruptClosedSegment: Bool
}

private extension Array where Element == RecordingSegment {
    func sortedForRecovery() -> [RecordingSegment] {
        sorted { lhs, rhs in
            if lhs.track != rhs.track {
                return lhs.track.rawValue < rhs.track.rawValue
            }
            if lhs.index != rhs.index {
                return lhs.index < rhs.index
            }
            return lhs.url.path < rhs.url.path
        }
    }
}
