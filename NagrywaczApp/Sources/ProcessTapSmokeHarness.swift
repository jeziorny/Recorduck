#if DEBUG
import AppKit
import CoreAudio
import Foundation
import NagrywaczAudio
import NagrywaczAudioHAL

@MainActor
final class ProcessTapSmokeHarness: @unchecked Sendable {
    private enum Mode: String {
        case process
        case meetChrome = "meet-chrome"
    }

    private let resultURL: URL
    private let mode: Mode
    private let minimumDurationSeconds: TimeInterval
    private let requireUpdate: Bool
    private let monitor = AudioHardwareProcessMonitor()
    private let capture = PrivateProcessTapCapture()
    private let grouper = AudioSourceGrouper()
    private let captureQueue = DispatchQueue(
        label: "pl.jakubjeziorny.Recorduck.process-tap-smoke",
        qos: .userInitiated
    )
    private var timeout: DispatchWorkItem?
    private var player: Process?
    private var targetProcessID: Int32?
    private var sourceProcessIDs: [Int32] = []
    private var sourceObjectIDs: [UInt32] = []
    private var updateCount = 0
    private var observedNonZeroAudio = false
    private var captureStartedAt: Date?
    private var didStartCapture = false
    private var captureStartInProgress = false
    private var didFinish = false

    static func fromEnvironment() -> ProcessTapSmokeHarness? {
        guard
            let path = ProcessInfo.processInfo.environment[
                "NAGRYWACZ_PROCESS_TAP_SMOKE_RESULT"
            ],
            !path.isEmpty
        else {
            return nil
        }
        let mode = Mode(
            rawValue: ProcessInfo.processInfo.environment[
                "NAGRYWACZ_PROCESS_TAP_SMOKE_MODE"
            ] ?? Mode.process.rawValue
        ) ?? .process
        let minimumDurationSeconds = TimeInterval(
            ProcessInfo.processInfo.environment[
                "NAGRYWACZ_PROCESS_TAP_SMOKE_MINIMUM_DURATION_SECONDS"
            ] ?? ""
        ) ?? (mode == .meetChrome ? 2 : 0)
        let requireUpdate = ProcessInfo.processInfo.environment[
            "NAGRYWACZ_PROCESS_TAP_SMOKE_REQUIRE_UPDATE"
        ] == "1"
        return ProcessTapSmokeHarness(
            resultURL: URL(fileURLWithPath: path),
            mode: mode,
            minimumDurationSeconds: minimumDurationSeconds,
            requireUpdate: requireUpdate
        )
    }

    private init(
        resultURL: URL,
        mode: Mode,
        minimumDurationSeconds: TimeInterval,
        requireUpdate: Bool
    ) {
        self.resultURL = resultURL
        self.mode = mode
        self.minimumDurationSeconds = minimumDurationSeconds
        self.requireUpdate = requireUpdate
    }

    func start() {
        do {
            NSApplication.shared.activate()
            try monitor.start { [weak self] result in
                guard case let .success(processes) = result else {
                    return
                }
                Task { @MainActor [weak self] in
                    self?.handle(processes: processes)
                }
            }

            switch mode {
            case .process:
                let player = Process()
                player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
                player.arguments = [
                    "--volume", "0.02",
                    "--rate", "0.1",
                    "/System/Library/Sounds/Funk.aiff",
                ]
                try player.run()
                self.player = player
                targetProcessID = player.processIdentifier
            case .meetChrome:
                break
            }

            let timeoutMode = mode.rawValue
            let timeout = DispatchWorkItem { [weak self] in
                self?.finish(
                    success: false,
                    error: "Process Tap did not deliver non-zero \(timeoutMode) audio in time"
                )
            }
            self.timeout = timeout
            DispatchQueue.main.asyncAfter(
                deadline: .now() + 90,
                execute: timeout
            )
        } catch {
            finish(success: false, error: String(describing: error))
        }
    }

    private func handle(processes: [NagrywaczAudio.AudioHardwareProcess]) {
        switch mode {
        case .process:
            handleProcessMode(processes: processes)
        case .meetChrome:
            handleMeetChromeMode(processes: processes)
        }
    }

    private func handleProcessMode(
        processes: [NagrywaczAudio.AudioHardwareProcess]
    ) {
        guard !didStartCapture, let targetProcessID else {
            return
        }
        let objectIDs = processes
            .filter { $0.pid == targetProcessID }
            .map(\.objectID)
        guard !objectIDs.isEmpty else {
            return
        }

        startCapture(processObjectIDs: objectIDs)
    }

    private func handleMeetChromeMode(
        processes: [NagrywaczAudio.AudioHardwareProcess]
    ) {
        let mappedProcesses = NSRunningApplicationMapper().map(processes)
        guard
            let source = grouper.group(mappedProcesses)
                .first(where: { $0.application == .chrome }),
            !source.processObjectIDs.isEmpty
        else {
            return
        }

        if !didStartCapture {
            sourceProcessIDs = source.processIDs
            sourceObjectIDs = source.processObjectIDs
            startCapture(processObjectIDs: source.processObjectIDs)
            return
        }

        let previousObjectIDs = sourceObjectIDs
        guard source.processObjectIDs != previousObjectIDs else {
            return
        }
        sourceObjectIDs = source.processObjectIDs
        sourceProcessIDs = source.processIDs
        let capture = capture
        let harness = self
        let replacementObjectIDs = source.processObjectIDs
        captureQueue.async {
            do {
                try capture.update(processObjectIDs: replacementObjectIDs)
                Task { @MainActor in
                    harness.updateCount += 1
                    harness.finishMeetChromeIfReady()
                }
            } catch {
                Task { @MainActor in
                    harness.finish(
                        success: false,
                        error: "Process Tap update failed: \(error)"
                    )
                }
            }
        }
    }

    private func startCapture(processObjectIDs: [UInt32]) {
        guard !didStartCapture else {
            return
        }
        didStartCapture = true
        captureStartInProgress = true
        captureStartedAt = Date()
        if mode == .process {
            monitor.stop()
        }

        let capture = capture
        let harness = self
        captureQueue.async {
            do {
                try capture.start(processObjectIDs: processObjectIDs) {
                    inputTime,
                    inputData in
                    guard
                        inputTime.mHostTime > 0,
                        Self.containsNonZeroAudio(inputData)
                    else {
                        return
                    }
                    Task { @MainActor in
                        harness.handleNonZeroAudio()
                    }
                }
                Task { @MainActor in
                    harness.captureStartInProgress = false
                }
            } catch {
                Task { @MainActor in
                    harness.captureStartInProgress = false
                    harness.finish(
                        success: false,
                        error: String(describing: error)
                    )
                }
            }
        }
    }

    private func handleNonZeroAudio() {
        observedNonZeroAudio = true
        switch mode {
        case .process:
            finish(success: true, error: nil)
        case .meetChrome:
            finishMeetChromeIfReady()
        }
    }

    private func finishMeetChromeIfReady() {
        guard observedNonZeroAudio else {
            return
        }
        guard !requireUpdate || updateCount > 0 else {
            return
        }

        let elapsed = captureStartedAt.map { Date().timeIntervalSince($0) }
            ?? 0
        let remaining = minimumDurationSeconds - elapsed
        guard remaining <= 0 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + remaining) {
                self.finishMeetChromeIfReady()
            }
            return
        }

        finish(success: true, error: nil)
    }

    private func finish(success: Bool, error: String?) {
        guard !didFinish else {
            return
        }
        didFinish = true
        timeout?.cancel()
        monitor.stop()
        if !captureStartInProgress {
            try? capture.stop()
        }
        if player?.isRunning == true {
            player?.terminate()
        }

        var result: [String: Any] = [
            "application": mode == .meetChrome ? "chrome" : "process",
            "mode": mode.rawValue,
            "success": success,
            "privateTap": true,
            "muteBehavior": "unmuted",
            "minimumDurationSeconds": minimumDurationSeconds,
            "nonZeroAudio": observedNonZeroAudio,
            "requireUpdate": requireUpdate,
            "sourceObjectIDs": sourceObjectIDs,
            "sourceProcessCount": sourceProcessIDs.count,
            "sourceProcessIDs": sourceProcessIDs,
            "updateCount": updateCount,
        ]
        if let error {
            result["error"] = error
        }
        if
            let data = try? JSONSerialization.data(
                withJSONObject: result,
                options: [.prettyPrinted, .sortedKeys]
            )
        {
            try? data.write(to: resultURL, options: .atomic)
        }
        NSApplication.shared.terminate(nil)
    }

    nonisolated private static func containsNonZeroAudio(
        _ inputData: UnsafePointer<AudioBufferList>
    ) -> Bool {
        let mutableList = UnsafeMutablePointer(mutating: inputData)
        for buffer in UnsafeMutableAudioBufferListPointer(mutableList) {
            guard
                buffer.mDataByteSize > 0,
                let data = buffer.mData
            else {
                continue
            }
            let bytes = UnsafeRawBufferPointer(
                start: data,
                count: Int(buffer.mDataByteSize)
            )
            if bytes.contains(where: { $0 != 0 }) {
                return true
            }
        }
        return false
    }
}
#endif
