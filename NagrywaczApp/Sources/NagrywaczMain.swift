import AppKit
import NagrywaczAudioHAL
import NagrywaczCore
import Shared

@main
@MainActor
enum NagrywaczMain {
    static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()

        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItemController: StatusItemController?
    private var destinationSettingsWindowController:
        DestinationSettingsWindowController?
    private var transcriptionWorkerClient: TranscriptionWorkerClient?
    private var pendingDeepLinks: [NagrywaczDeepLink] = []
    #if DEBUG
    private var processTapSmokeHarness: ProcessTapSmokeHarness?
    private var microphoneSmokeHarness: MicrophoneSmokeHarness?
    private var dualTrackPipelineSmokeHarness: DualTrackPipelineSmokeHarness?
    #endif

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSAppleEventManager.shared().setEventHandler(
            self,
            andSelector: #selector(handleGetURLEvent(_:withReplyEvent:)),
            forEventClass: AEEventClass(kInternetEventClass),
            andEventID: AEEventID(kAEGetURL)
        )
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if let harness = DualTrackPipelineSmokeHarness.fromEnvironment() {
            dualTrackPipelineSmokeHarness = harness
            harness.start()
            return
        }
        if let harness = MicrophoneSmokeHarness.fromEnvironment() {
            microphoneSmokeHarness = harness
            harness.start()
            return
        }
        if let harness = ProcessTapSmokeHarness.fromEnvironment() {
            processTapSmokeHarness = harness
            harness.start()
            return
        }
        #endif

        let permissionCoordinator = PermissionCoordinator(
            authorizer: MacCapturePermissionAuthorizer()
        )
        let applicationSupportDirectory = (
            try? FileSessionStore.defaultApplicationSupportDirectory()
        ) ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("Recorduck", isDirectory: true)
        let sessionStore = FileSessionStore(
            applicationSupportDirectory: applicationSupportDirectory
        )
        let destinationFolderBookmarkStore =
            DestinationFolderBookmarkStore(
                applicationSupportDirectory: applicationSupportDirectory
            )
        let sourceResolver = AudioSourceResolver()
        let recordingController = ManualRecordingController(
            sessionStore: sessionStore,
            destinationFolderBookmarkStore: destinationFolderBookmarkStore,
            sourceResolver: sourceResolver
        )
        let settingsWindowController =
            DestinationSettingsWindowController(
                applicationSupportDirectory: applicationSupportDirectory,
                destinationFolderBookmarkStore:
                    destinationFolderBookmarkStore
            )
        destinationSettingsWindowController = settingsWindowController
        statusItemController = StatusItemController(
            statusBar: .system,
            permissionCoordinator: permissionCoordinator,
            recordingController: recordingController,
            destinationSettingsWindowController: settingsWindowController,
            sourceResolver: sourceResolver
        )
        flushPendingDeepLinks()

        #if DEBUG
        SmokeReadinessSignal.reportStatusItemCreatedIfRequested()
        processModelWithWorkerIfRequested()
        pingWorkerIfRequested()
        #endif
    }

    @objc
    private func handleGetURLEvent(
        _ event: NSAppleEventDescriptor,
        withReplyEvent replyEvent: NSAppleEventDescriptor
    ) {
        guard
            let urlString = event.paramDescriptor(
                forKeyword: keyDirectObject
            )?.stringValue,
            let url = URL(string: urlString),
            let deepLink = NagrywaczDeepLink(url: url)
        else {
            return
        }

        route(deepLink)
    }

    private func route(_ deepLink: NagrywaczDeepLink) {
        guard let statusItemController else {
            pendingDeepLinks.append(deepLink)
            return
        }
        statusItemController.handle(deepLink)
    }

    private func flushPendingDeepLinks() {
        let deepLinks = pendingDeepLinks
        pendingDeepLinks.removeAll()
        for deepLink in deepLinks {
            route(deepLink)
        }
    }

    #if DEBUG
    private func pingWorkerIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["NAGRYWACZ_XPC_SMOKE_READY_FILE"] else {
            return
        }

        let client = TranscriptionWorkerClient()
        transcriptionWorkerClient = client
        client.ping { response in
            guard response == "pong" else {
                return
            }
            client.process(
                WorkerTranscriptionRequest(
                    requestID: UUID(
                        uuidString:
                            "00000000-0000-0000-0000-000000000001"
                    )!,
                    modelFolderPath:
                        "/__nagrywacz_missing_model_for_xpc_smoke__",
                    tokenizerFolderPath:
                        "/__nagrywacz_missing_tokenizer_for_xpc_smoke__",
                    audioFilePath:
                        "/__nagrywacz_missing_audio_for_xpc_smoke__.caf",
                    language: "pl"
                )
            ) { result in
                guard
                    case let .success(response) = result,
                    case let .failure(failure) = response.outcome,
                    failure.code == .modelUnavailable
                else {
                    return
                }
                let data = Data(
                    "xpc-pong-and-process".utf8
                )
                try? data.write(
                    to: URL(fileURLWithPath: path),
                    options: .atomic
                )
            }
        }
    }

    private func processModelWithWorkerIfRequested() {
        let environment = ProcessInfo.processInfo.environment
        guard
            let resultPath = environment[
                "NAGRYWACZ_XPC_MODEL_SMOKE_RESULT"
            ],
            let modelPath = environment[
                "NAGRYWACZ_XPC_MODEL_SMOKE_MODEL"
            ],
            let tokenizerPath = environment[
                "NAGRYWACZ_XPC_MODEL_SMOKE_TOKENIZER"
            ],
            let audioPath = environment[
                "NAGRYWACZ_XPC_MODEL_SMOKE_AUDIO"
            ]
        else {
            return
        }

        let client = TranscriptionWorkerClient()
        transcriptionWorkerClient = client
        client.process(
            WorkerTranscriptionRequest(
                requestID: UUID(
                    uuidString:
                        "00000000-0000-0000-0000-000000000002"
                )!,
                modelFolderPath: modelPath,
                tokenizerFolderPath: tokenizerPath,
                audioFilePath: audioPath,
                language: environment[
                    "NAGRYWACZ_XPC_MODEL_SMOKE_LANGUAGE"
                ] ?? "en"
            )
        ) { result in
            let data: Data
            switch result {
            case let .success(response):
                data = (try? WorkerMessageCodec.encode(response))
                    ?? Data()
            case let .failure(error):
                data = Data(
                    "client-error: \(error)".utf8
                )
            }
            try? data.write(
                to: URL(fileURLWithPath: resultPath),
                options: .atomic
            )
        }
    }
    #endif
}

#if DEBUG
private enum SmokeReadinessSignal {
    static func reportStatusItemCreatedIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["NAGRYWACZ_SMOKE_READY_FILE"] else {
            return
        }

        let data = Data("status-item-created".utf8)
        try? data.write(to: URL(fileURLWithPath: path), options: .atomic)
    }
}
#endif
