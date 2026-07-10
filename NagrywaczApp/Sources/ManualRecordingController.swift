import CoreAudio
import Darwin
import Foundation
import NagrywaczAudio
import NagrywaczAudioHAL
import NagrywaczCore

actor ManualRecordingController {
    private let defaultSessionStore: FileSessionStore
    private let destinationFolderBookmarkStore: DestinationFolderBookmarkStore?
    private let sourceResolver: AudioSourceResolver
    private var activeRun: ActiveRecordingRun?

    init(
        sessionStore: FileSessionStore,
        destinationFolderBookmarkStore: DestinationFolderBookmarkStore? = nil,
        sourceResolver: AudioSourceResolver = AudioSourceResolver()
    ) {
        defaultSessionStore = sessionStore
        self.destinationFolderBookmarkStore = destinationFolderBookmarkStore
        self.sourceResolver = sourceResolver
    }

    func status() -> ManualRecordingStatus {
        guard let activeRun else {
            return ManualRecordingStatus(
                isRecording: false,
                sessionID: nil,
                outputDirectory: nil,
                sourceName: nil,
                startedAt: nil,
                message: "Gotowy"
            )
        }
        return ManualRecordingStatus(
            isRecording: true,
            sessionID: activeRun.session.id,
            outputDirectory: activeRun.outputDirectory,
            sourceName: activeRun.source.name,
            startedAt: activeRun.session.startedAt,
            message: "Nagrywanie: \(activeRun.source.name)"
        )
    }

    func startFirstAvailableSource() async throws -> ManualRecordingStatus {
        guard activeRun == nil else {
            return status()
        }
        guard let source = try sourceResolver.resolve().first else {
            throw ManualRecordingControllerError.noActiveAudioSource
        }
        return try await start(source: source)
    }

    func startPreferredSource(
        application: ConferenceApplication,
        waitTimeout: TimeInterval = 45,
        pollIntervalNanoseconds: UInt64 = 500_000_000
    ) async throws -> ManualRecordingStatus {
        let deadline = Date().addingTimeInterval(waitTimeout)

        while true {
            guard activeRun == nil else {
                return status()
            }

            let sources = try sourceResolver.resolve()
            if let source = sources.first(where: { $0.application == application }) {
                return try await start(source: source)
            }

            guard Date() < deadline else {
                throw ManualRecordingControllerError.preferredAudioSourceUnavailable(
                    application
                )
            }

            try await Task.sleep(nanoseconds: pollIntervalNanoseconds)
        }
    }

    func stop() async throws -> ManualRecordingStatus {
        guard let run = activeRun else {
            return status()
        }
        activeRun = nil
        defer {
            run.stopAccessingSecurityScopedDestination()
        }

        run.drainTask.cancel()
        await run.drainTask.value

        try? run.processTapCapture.stop()
        await run.microphoneCapture.stop()

        _ = try await run.pipeline.drain(
            microphone: run.microphoneRing,
            remote: run.remoteRing
        )
        _ = try await run.pipeline.finalize()

        let endedAt = Date()
        let finalizing = run.session.copy(
            state: .finalizing,
            endedAt: endedAt
        )
        try await run.sessionStore.save(finalizing)
        try await run.sessionStore.append(
            SessionJournalEvent(
                timestamp: endedAt,
                kind: .recordingStopped,
                message: ""
            ),
            to: run.session.id
        )
        let queued = run.session.copy(
            state: .queued,
            endedAt: endedAt
        )
        try await run.sessionStore.save(queued)
        try await run.sessionStore.append(
            SessionJournalEvent(
                timestamp: endedAt,
                kind: .processingQueued,
                message: ""
            ),
            to: run.session.id
        )

        return ManualRecordingStatus(
            isRecording: false,
            sessionID: run.session.id,
            outputDirectory: run.outputDirectory,
            sourceName: run.source.name,
            startedAt: run.session.startedAt,
            message: "Zapisano sesję: \(run.outputDirectory.path)"
        )
    }

    private func start(
        source: NagrywaczAudio.AudioSource
    ) async throws -> ManualRecordingStatus {
        let destination = try await recordingDestination()
        let sessionStore = destination.sessionStore
        var completedStart = false
        defer {
            if !completedStart {
                destination.stopAccessingSecurityScopedDestination()
            }
        }

        let sessionID = UUID()
        let startedAt = Date()
        let session = RecordingSession(
            id: sessionID,
            state: .recording,
            startedAt: startedAt,
            endedAt: nil,
            source: NagrywaczCore.AudioSource(
                id: source.id,
                bundleIdentifier: source.bundleID,
                displayName: source.name,
                processObjectIDs: source.processObjectIDs,
                processIdentifiers: source.processIDs
            ),
            microphone: AudioDevice(
                id: "default",
                displayName: "Domyślny mikrofon"
            ),
            tracks: [.microphonePCM16kMono, .remotePCM16kMono],
            processing: .init(
                locale: "pl-PL",
                preset: .balanced,
                attempt: 0
            )
        )
        try await sessionStore.save(session)
        try await sessionStore.append(
            SessionJournalEvent(
                timestamp: startedAt,
                kind: .recordingStarted,
                message: ""
            ),
            to: sessionID
        )

        let outputDirectory = sessionStore.sessionDirectory(for: sessionID)
        let originHostTime = mach_absolute_time()
        let timeline = try MonotonicAudioTimeline(
            originHostTime: originHostTime,
            ticksPerSecond: try hostTicksPerSecond()
        )
        let pipeline = try DualTrackAudioPipeline(
            rootDirectory: outputDirectory,
            timeline: timeline
        )
        let microphoneRing = try SPSCAudioRingBuffer(
            slotCount: 256,
            bytesPerSlot: 1_048_576
        )
        let remoteRing = try SPSCAudioRingBuffer(
            slotCount: 256,
            bytesPerSlot: 1_048_576
        )

        let microphoneCapture = AVAudioEngineMicrophoneCapture()
        try await microphoneCapture.start(
            deviceID: nil,
            ringBuffer: microphoneRing
        )

        let processTapCapture = PrivateProcessTapCapture()
        let remoteWriterBox = ManualProcessTapWriterBox()
        do {
            try processTapCapture.start(
                processObjectIDs: source.processObjectIDs
            ) { inputTime, inputData in
                remoteWriterBox.write(
                    inputTime: inputTime,
                    inputData: inputData
                )
            }
            guard
                case let .running(_, aggregateDeviceID) =
                    processTapCapture.state
            else {
                throw ManualRecordingControllerError.processTapDidNotStart
            }
            let streamFormat = try readStreamFormat(deviceID: aggregateDeviceID)
            remoteWriterBox.set(
                ProcessTapRingBufferWriter(
                    ringBuffer: remoteRing,
                    streamFormat: streamFormat
                )
            )
        } catch {
            await microphoneCapture.stop()
            try? processTapCapture.stop()
            throw error
        }

        let drainTask = Task.detached {
            while !Task.isCancelled {
                _ = try? await pipeline.drain(
                    microphone: microphoneRing,
                    remote: remoteRing
                )
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
            _ = try? await pipeline.drain(
                microphone: microphoneRing,
                remote: remoteRing
            )
        }

        let run = ActiveRecordingRun(
            session: session,
            sessionStore: sessionStore,
            source: source,
            outputDirectory: outputDirectory,
            pipeline: pipeline,
            microphoneRing: microphoneRing,
            remoteRing: remoteRing,
            microphoneCapture: microphoneCapture,
            processTapCapture: processTapCapture,
            drainTask: drainTask,
            securityScopedDestinationURL: destination
                .securityScopedDestinationURL
        )
        activeRun = run
        completedStart = true
        return status()
    }

    private func recordingDestination() async throws -> RecordingDestination {
        guard let destinationFolderBookmarkStore else {
            return RecordingDestination(
                sessionStore: defaultSessionStore,
                securityScopedDestinationURL: nil
            )
        }

        let bookmark: DestinationFolderBookmark?
        do {
            bookmark = try await destinationFolderBookmarkStore.resolve()
        } catch {
            throw ManualRecordingControllerError.destinationFolderUnavailable(
                String(describing: error)
            )
        }
        guard let bookmark else {
            return RecordingDestination(
                sessionStore: defaultSessionStore,
                securityScopedDestinationURL: nil
            )
        }

        let shouldStopAccessing = bookmark.url
            .startAccessingSecurityScopedResource()
        return RecordingDestination(
            sessionStore: FileSessionStore(
                sessionsDirectory: bookmark.url
            ),
            securityScopedDestinationURL: shouldStopAccessing
                ? bookmark.url
                : nil
        )
    }

    private func hostTicksPerSecond() throws -> Double {
        var info = mach_timebase_info_data_t()
        let status = mach_timebase_info(&info)
        guard status == KERN_SUCCESS, info.numer > 0, info.denom > 0 else {
            throw ManualRecordingControllerError.hostClockUnavailable
        }
        let nanosecondsPerTick = Double(info.numer) / Double(info.denom)
        return 1_000_000_000 / nanosecondsPerTick
    }

    private func readStreamFormat(
        deviceID: AudioObjectID
    ) throws -> AudioStreamBasicDescription {
        for scope in [
            kAudioObjectPropertyScopeInput,
            kAudioObjectPropertyScopeOutput,
            kAudioObjectPropertyScopeGlobal,
        ] {
            var address = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamFormat,
                mScope: scope,
                mElement: kAudioObjectPropertyElementMain
            )
            var format = AudioStreamBasicDescription()
            var dataSize = UInt32(
                MemoryLayout<AudioStreamBasicDescription>.size
            )
            let status = AudioObjectGetPropertyData(
                deviceID,
                &address,
                0,
                nil,
                &dataSize,
                &format
            )
            if
                status == noErr,
                format.mSampleRate > 0,
                format.mBytesPerFrame > 0,
                format.mChannelsPerFrame > 0
            {
                return format
            }
        }
        throw ManualRecordingControllerError.streamFormatUnavailable
    }
}

struct ManualRecordingStatus: Sendable, Equatable {
    let isRecording: Bool
    let sessionID: UUID?
    let outputDirectory: URL?
    let sourceName: String?
    let startedAt: Date?
    let message: String
}

enum ManualRecordingControllerError:
    Error,
    Sendable,
    CustomStringConvertible
{
    case noActiveAudioSource
    case preferredAudioSourceUnavailable(ConferenceApplication)
    case processTapDidNotStart
    case streamFormatUnavailable
    case hostClockUnavailable
    case destinationFolderUnavailable(String)

    var description: String {
        switch self {
        case .noActiveAudioSource:
            return "Brak aktywnego źródła audio. Uruchom Meet, Teams albo Zoom z odtwarzanym dźwiękiem i odśwież źródła."
        case let .preferredAudioSourceUnavailable(application):
            switch application {
            case .chrome:
                return "Nie widzę aktywnego dźwięku z Google Meet/Chrome. Dołącz do rozmowy albo odtwórz dźwięk w Meet i spróbuj ponownie."
            case .teams:
                return "Nie widzę aktywnego dźwięku z Microsoft Teams."
            case .zoom:
                return "Nie widzę aktywnego dźwięku z Zoom."
            case .other:
                return "Nie widzę aktywnego dźwięku z wybranej aplikacji."
            }
        case .processTapDidNotStart:
            return "Nie udało się uruchomić Process Tap."
        case .streamFormatUnavailable:
            return "Nie udało się odczytać formatu audio Process Tap."
        case .hostClockUnavailable:
            return "Nie udało się odczytać zegara hosta."
        case let .destinationFolderUnavailable(message):
            return "Nie udało się użyć folderu transkrypcji: \(message)"
        }
    }
}

private struct ActiveRecordingRun {
    let session: RecordingSession
    let sessionStore: FileSessionStore
    let source: NagrywaczAudio.AudioSource
    let outputDirectory: URL
    let pipeline: DualTrackAudioPipeline
    let microphoneRing: SPSCAudioRingBuffer
    let remoteRing: SPSCAudioRingBuffer
    let microphoneCapture: AVAudioEngineMicrophoneCapture
    let processTapCapture: PrivateProcessTapCapture
    let drainTask: Task<Void, Never>
    let securityScopedDestinationURL: URL?

    func stopAccessingSecurityScopedDestination() {
        securityScopedDestinationURL?.stopAccessingSecurityScopedResource()
    }
}

private struct RecordingDestination {
    let sessionStore: FileSessionStore
    let securityScopedDestinationURL: URL?

    func stopAccessingSecurityScopedDestination() {
        securityScopedDestinationURL?.stopAccessingSecurityScopedResource()
    }
}

private final class ManualProcessTapWriterBox: @unchecked Sendable {
    private let lock = NSLock()
    private var writer: ProcessTapRingBufferWriter?

    func set(_ writer: ProcessTapRingBufferWriter) {
        lock.withLock {
            self.writer = writer
        }
    }

    func write(
        inputTime: AudioTimeStamp,
        inputData: UnsafePointer<AudioBufferList>
    ) {
        lock.withLock {
            writer?.write(inputTime: inputTime, inputData: inputData)
            return ()
        }
    }
}

private extension RecordingSession {
    func copy(
        state: RecordingState,
        endedAt: Date?
    ) -> RecordingSession {
        RecordingSession(
            schemaVersion: schemaVersion,
            id: id,
            state: state,
            startedAt: startedAt,
            endedAt: endedAt,
            source: source,
            microphone: microphone,
            tracks: tracks,
            processing: processing
        )
    }
}
