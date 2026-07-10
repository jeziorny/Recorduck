import AppKit
import NagrywaczAudio
import NagrywaczAudioHAL
import NagrywaczCore

@MainActor
final class StatusItemController: NSObject {
    private let statusItem: NSStatusItem
    private let permissionCoordinator: PermissionCoordinator
    private let sourceResolver: AudioSourceResolver
    private let recordingController: ManualRecordingController
    private let destinationSettingsWindowController:
        DestinationSettingsWindowController
    private let menu = NSMenu()
    private let stateItem = NSMenuItem()
    private let startRecordingItem = NSMenuItem()
    private let startMeetRecordingItem = NSMenuItem()
    private let stopRecordingItem = NSMenuItem()
    private let microphonePermissionItem = NSMenuItem()
    private let systemAudioPermissionItem = NSMenuItem()
    private let requestPermissionsItem = NSMenuItem()
    private let sourceHeaderItem = NSMenuItem()
    private let refreshSourcesItem = NSMenuItem()
    private var sourceItems: [NSMenuItem] = []

    init(
        statusBar: NSStatusBar,
        permissionCoordinator: PermissionCoordinator,
        recordingController: ManualRecordingController,
        destinationSettingsWindowController:
            DestinationSettingsWindowController,
        sourceResolver: AudioSourceResolver = AudioSourceResolver()
    ) {
        self.permissionCoordinator = permissionCoordinator
        self.sourceResolver = sourceResolver
        self.recordingController = recordingController
        self.destinationSettingsWindowController =
            destinationSettingsWindowController
        statusItem = statusBar.statusItem(withLength: NSStatusItem.squareLength)
        super.init()

        statusItem.button?.image = StatusItemIcon.makeImage()
        statusItem.button?.toolTip = "Recorduck"

        configureMenu()
        refreshPermissions()
        refreshSources()
    }

    private func configureMenu() {
        stateItem.title = "Recorduck: gotowy"
        stateItem.isEnabled = false
        menu.addItem(stateItem)
        menu.addItem(.separator())

        startRecordingItem.title = "Start nagrywania"
        startRecordingItem.target = self
        startRecordingItem.action = #selector(startRecording)
        menu.addItem(startRecordingItem)

        startMeetRecordingItem.title = "Start Meet/Chrome"
        startMeetRecordingItem.target = self
        startMeetRecordingItem.action = #selector(startMeetRecording)
        menu.addItem(startMeetRecordingItem)

        stopRecordingItem.title = "Stop nagrywania"
        stopRecordingItem.target = self
        stopRecordingItem.action = #selector(stopRecording)
        stopRecordingItem.isEnabled = false
        menu.addItem(stopRecordingItem)

        menu.addItem(.separator())

        microphonePermissionItem.isEnabled = false
        systemAudioPermissionItem.isEnabled = false
        microphonePermissionItem.title = "Mikrofon: sprawdzanie…"
        systemAudioPermissionItem.title = "Dźwięk systemowy: sprawdzanie…"
        menu.addItem(microphonePermissionItem)
        menu.addItem(systemAudioPermissionItem)

        requestPermissionsItem.title = "Poproś o uprawnienia"
        requestPermissionsItem.target = self
        requestPermissionsItem.action = #selector(requestPermissions)
        menu.addItem(requestPermissionsItem)

        menu.addItem(.separator())
        sourceHeaderItem.title = "Źródła audio: sprawdzanie…"
        sourceHeaderItem.isEnabled = false
        menu.addItem(sourceHeaderItem)

        refreshSourcesItem.title = "Odśwież źródła"
        refreshSourcesItem.target = self
        refreshSourcesItem.action = #selector(refreshSourcesFromMenu)
        menu.addItem(refreshSourcesItem)

        menu.addItem(.separator())
        let settingsItem = NSMenuItem(
            title: "Ustawienia...",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())
        let quitItem = NSMenuItem(
            title: "Zamknij Recorduck",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    private func refreshPermissions() {
        let coordinator = permissionCoordinator
        Task { [weak self] in
            let snapshot = await coordinator.snapshot()
            self?.apply(snapshot)
        }
    }

    private func applyRecordingStatus(_ status: ManualRecordingStatus) {
        stateItem.title = status.message
        startRecordingItem.isEnabled = !status.isRecording
        startMeetRecordingItem.isEnabled = !status.isRecording
        stopRecordingItem.isEnabled = status.isRecording
        if status.isRecording {
            statusItem.button?.contentTintColor = .systemRed
        } else {
            statusItem.button?.contentTintColor = nil
        }
    }

    private func apply(_ snapshot: PermissionSnapshot) {
        microphonePermissionItem.title = permissionTitle(
            "Mikrofon",
            status: snapshot.status(for: .microphone)
        )
        systemAudioPermissionItem.title = permissionTitle(
            "Dźwięk systemowy",
            status: snapshot.status(for: .systemAudio),
            notDeterminedSuffix: "sprawdzany przy starcie nagrania"
        )
        requestPermissionsItem.isEnabled = !snapshot.requestablePermissions
            .filter { $0 == .microphone }
            .isEmpty
    }

    private func permissionTitle(
        _ label: String,
        status: AuthorizationStatus,
        notDeterminedSuffix: String = "nie poproszono"
    ) -> String {
        let statusLabel: String
        switch status {
        case .notDetermined:
            statusLabel = notDeterminedSuffix
        case .denied:
            statusLabel = "odmówiono"
        case .restricted:
            statusLabel = "ograniczone przez system"
        case .authorized:
            statusLabel = "przyznane"
        }
        return "\(label): \(statusLabel)"
    }

    @objc
    private func requestPermissions() {
        requestPermissionsItem.isEnabled = false
        let coordinator = permissionCoordinator
        Task { [weak self] in
            let snapshot = await coordinator.requestMissing()
            self?.apply(snapshot)
        }
    }

    @objc
    private func refreshSourcesFromMenu() {
        refreshSources()
    }

    @objc
    private func startRecording() {
        start(.firstAvailable)
    }

    @objc
    private func startMeetRecording() {
        start(.meet)
    }

    func handle(_ deepLink: NagrywaczDeepLink) {
        switch deepLink {
        case .startMeet:
            start(.meet)
        case .stop:
            stopRecording()
        }
    }

    private func start(_ request: RecordingStartRequest) {
        startRecordingItem.isEnabled = false
        startMeetRecordingItem.isEnabled = false
        stateItem.title = request.pendingTitle
        let controller = recordingController
        Task { [weak self] in
            do {
                let status = try await request.start(using: controller)
                self?.applyRecordingStatus(status)
                self?.refreshSources()
            } catch {
                self?.applyStartFailure(error)
            }
        }
    }

    private func applyStartFailure(_ error: Error) {
        stateItem.title = "Nie rozpoczęto nagrywania"
        startRecordingItem.isEnabled = true
        startMeetRecordingItem.isEnabled = true
        stopRecordingItem.isEnabled = false
        statusItem.button?.contentTintColor = nil
        showStartFailureAlert(message: String(describing: error))
        refreshSources()
    }

    private func showStartFailureAlert(message: String) {
        let alert = NSAlert()
        alert.messageText = "Nie udało się rozpocząć nagrywania"
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    @objc
    private func stopRecording() {
        stopRecordingItem.isEnabled = false
        stateItem.title = "Zatrzymywanie…"
        let controller = recordingController
        Task { [weak self] in
            do {
                let status = try await controller.stop()
                self?.applyRecordingStatus(status)
                self?.refreshSources()
            } catch {
                self?.stateItem.title = "Błąd stopu: \(error)"
                self?.startRecordingItem.isEnabled = false
                self?.startMeetRecordingItem.isEnabled = false
                self?.stopRecordingItem.isEnabled = true
            }
        }
    }

    @objc
    private func openSettings() {
        destinationSettingsWindowController.showSettings()
    }

    private func refreshSources() {
        sourceHeaderItem.title = "Źródła audio: sprawdzanie…"
        let resolver = sourceResolver
        Task { [weak self] in
            let result = Result {
                try resolver.resolve()
            }
            self?.applySources(result)
        }
    }

    private func applySources(
        _ result: Result<[NagrywaczAudio.AudioSource], Error>
    ) {
        for item in sourceItems {
            menu.removeItem(item)
        }
        sourceItems = []

        switch result {
        case let .success(sources):
            if sources.isEmpty {
                sourceHeaderItem.title = "Źródła audio: brak aktywnego dźwięku"
                return
            }
            sourceHeaderItem.title = "Źródła audio: \(sources.count)"
            insertSourceItems(
                sources.map(sourceMenuTitle)
            )
        case let .failure(error):
            sourceHeaderItem.title = "Źródła audio: błąd"
            insertSourceItems([
                "Nie udało się odczytać źródeł: \(error)",
            ])
        }
    }

    private func insertSourceItems(_ titles: [String]) {
        let insertionIndex = menu.index(of: refreshSourcesItem) + 1
        for (offset, title) in titles.enumerated() {
            let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.insertItem(item, at: insertionIndex + offset)
            sourceItems.append(item)
        }
    }

    private func sourceMenuTitle(
        _ source: NagrywaczAudio.AudioSource
    ) -> String {
        let processCount = source.processObjectIDs.count
        let suffix = processCount == 1
            ? "1 proces"
            : "\(processCount) procesy"
        return "• \(source.name) — \(suffix)"
    }

    @objc
    private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

private enum RecordingStartRequest {
    case firstAvailable
    case meet

    var pendingTitle: String {
        switch self {
        case .firstAvailable:
            return "Start nagrywania…"
        case .meet:
            return "Czekam na dźwięk Meet/Chrome…"
        }
    }

    func start(
        using controller: ManualRecordingController
    ) async throws -> ManualRecordingStatus {
        switch self {
        case .firstAvailable:
            return try await controller.startFirstAvailableSource()
        case .meet:
            return try await controller.startPreferredSource(
                application: .chrome
            )
        }
    }
}

private enum StatusItemIcon {
    static func makeImage() -> NSImage {
        let image = NSImage(named: "RecorduckMenuBar-Template")
            ?? NSImage(size: NSSize(width: 18, height: 18))
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        image.accessibilityDescription = "Recorduck"
        return image
    }
}
