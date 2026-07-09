import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Domain state machines")
struct DomainStateMachineTests {
    @Test("Recording state exposes exactly the architecture-approved transitions")
    func recordingStateTransitionsMatchArchitecture() {
        let legalTransitions: Set<RecordingStateTransition> = [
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

        #expect(RecordingState.legalTransitions == legalTransitions)

        for from in RecordingState.allCases {
            for to in RecordingState.allCases {
                #expect(
                    from.canTransition(to: to)
                        == legalTransitions.contains(
                            .init(from: from, to: to)
                        )
                )
            }
        }
    }

    @Test("Illegal recording transitions are rejected")
    func illegalRecordingTransitionsAreRejected() {
        #expect(
            throws: RecordingStateTransitionError.illegal(
                from: .idle,
                to: .recording
            )
        ) {
            try RecordingState.idle.transitioned(to: .recording)
        }
    }

    @Test("Recording state transitions through the successful recording path")
    func recordingStateSuccessfulPath() throws {
        var state = RecordingState.idle

        #expect(state.allowedNextStates == [.preparing])
        try state.transition(to: .preparing)
        #expect(state.allowedNextStates == [.blocked, .recording])
        try state.transition(to: .recording)
        #expect(state.allowedNextStates == [.finalizing, .finalizingPartial])
        try state.transition(to: .finalizing)
        #expect(try state.transitioned(to: .queued) == .queued)
    }

    @Test("Recording state transitions through the recoverable blocked path")
    func recordingStateBlockedPath() throws {
        var state = RecordingState.preparing

        try state.transition(to: .blocked)
        #expect(state == .blocked)
        #expect(state.allowedNextStates == [.idle])
        try state.transition(to: .idle)
        #expect(state == .idle)
    }

    @Test("Processing state exposes exactly the architecture-approved transitions")
    func processingStateTransitionsMatchArchitecture() {
        let legalTransitions: Set<ProcessingStateTransition> = [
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

        #expect(ProcessingState.legalTransitions == legalTransitions)

        for from in ProcessingState.allCases {
            for to in ProcessingState.allCases {
                #expect(
                    from.canTransition(to: to)
                        == legalTransitions.contains(
                            .init(from: from, to: to)
                        )
                )
            }
        }
    }

    @Test("Illegal processing transitions are rejected")
    func illegalProcessingTransitionsAreRejected() {
        #expect(
            throws: ProcessingStateTransitionError.illegal(
                from: .completed,
                to: .exporting
            )
        ) {
            try ProcessingState.completed.transitioned(to: .exporting)
        }
    }

    @Test("Processing state transitions through the successful export path")
    func processingStateSuccessfulPath() throws {
        var state = ProcessingState.pending

        #expect(state.allowedNextStates == [.downloadingModel, .transcribing])
        try state.transition(to: .downloadingModel)
        #expect(state.allowedNextStates == [.pending])
        try state.transition(to: .pending)
        try state.transition(to: .transcribing)
        #expect(state.allowedNextStates == [.diarizing, .failed, .paused])
        try state.transition(to: .diarizing)
        #expect(state.allowedNextStates == [.composing, .failed, .paused])
        try state.transition(to: .composing)
        try state.transition(to: .exporting)
        #expect(try state.transitioned(to: .completed) == .completed)
    }

    @Test("Processing state supports pause and retry paths")
    func processingStatePauseAndRetryPaths() throws {
        var paused = ProcessingState.diarizing
        try paused.transition(to: .paused)
        try paused.transition(to: .pending)
        #expect(paused == .pending)

        var failed = ProcessingState.exporting
        try failed.transition(to: .failed)
        #expect(failed.allowedNextStates == [.pending])
        try failed.transition(to: .pending)
        #expect(failed == .pending)
    }
}
