import AppKit
import NagrywaczCore

@MainActor
final class DestinationSettingsWindowController: NSWindowController {
    private let applicationSupportDirectory: URL
    private let destinationFolderBookmarkStore: DestinationFolderBookmarkStore

    private let pathField = NSTextField(labelWithString: "")
    private let statusField = NSTextField(labelWithString: "")
    private let chooseButton = NSButton()
    private let openButton = NSButton()
    private let resetButton = NSButton()
    private var currentDestinationFolderURL: URL?

    private var defaultDestinationFolderURL: URL {
        applicationSupportDirectory
            .appendingPathComponent("Sessions", isDirectory: true)
            .standardizedFileURL
            .resolvingSymlinksInPath()
    }

    init(
        applicationSupportDirectory: URL,
        destinationFolderBookmarkStore: DestinationFolderBookmarkStore
    ) {
        self.applicationSupportDirectory = applicationSupportDirectory
            .standardizedFileURL
            .resolvingSymlinksInPath()
        self.destinationFolderBookmarkStore = destinationFolderBookmarkStore

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Ustawienia"
        window.isReleasedWhenClosed = false
        window.center()

        super.init(window: window)

        configureContent()
        refreshDestination()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func showSettings() {
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate()
        refreshDestination()
    }

    private func configureContent() {
        guard let window else {
            return
        }

        let contentView = NSView()
        window.contentView = contentView

        let mascotView = NSImageView()
        mascotView.image = NSImage(named: "RecorduckMascot-512")
        mascotView.imageScaling = .scaleProportionallyUpOrDown
        mascotView.translatesAutoresizingMaskIntoConstraints = false
        mascotView.setContentHuggingPriority(.required, for: .horizontal)
        mascotView.setContentHuggingPriority(.required, for: .vertical)

        let titleLabel = NSTextField(labelWithString: "Recorduck")
        titleLabel.font = .systemFont(ofSize: 24, weight: .semibold)

        let settingsLabel = NSTextField(labelWithString: "Ustawienia")
        settingsLabel.font = .systemFont(ofSize: 13, weight: .regular)
        settingsLabel.textColor = .secondaryLabelColor

        let titleStack = NSStackView(views: [
            titleLabel,
            settingsLabel,
        ])
        titleStack.orientation = .vertical
        titleStack.alignment = .leading
        titleStack.spacing = 2

        let headerStack = NSStackView(views: [
            mascotView,
            titleStack,
        ])
        headerStack.orientation = .horizontal
        headerStack.alignment = .centerY
        headerStack.spacing = 14

        let folderLabel = NSTextField(labelWithString: "Folder transkrypcji")
        folderLabel.font = .systemFont(ofSize: 13, weight: .semibold)

        pathField.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        pathField.textColor = .secondaryLabelColor
        pathField.lineBreakMode = .byTruncatingMiddle
        pathField.maximumNumberOfLines = 2
        pathField.allowsExpansionToolTips = true
        pathField.setContentCompressionResistancePriority(
            .defaultLow,
            for: .horizontal
        )

        statusField.font = .systemFont(ofSize: 12)
        statusField.textColor = .secondaryLabelColor
        statusField.maximumNumberOfLines = 2

        chooseButton.title = "Wybierz..."
        chooseButton.target = self
        chooseButton.action = #selector(chooseDestinationFolder)

        openButton.title = "Otwórz folder"
        openButton.target = self
        openButton.action = #selector(openDestinationFolder)

        resetButton.title = "Przywróć domyślny"
        resetButton.target = self
        resetButton.action = #selector(resetDestinationFolder)

        let buttonStack = NSStackView(views: [
            chooseButton,
            openButton,
            resetButton,
        ])
        buttonStack.orientation = .horizontal
        buttonStack.alignment = .centerY
        buttonStack.spacing = 8

        let stack = NSStackView(views: [
            headerStack,
            spacer(height: 10),
            folderLabel,
            pathField,
            statusField,
            spacer(height: 8),
            buttonStack,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false

        contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(
                equalTo: contentView.leadingAnchor,
                constant: 28
            ),
            stack.trailingAnchor.constraint(
                equalTo: contentView.trailingAnchor,
                constant: -28
            ),
            stack.topAnchor.constraint(
                equalTo: contentView.topAnchor,
                constant: 24
            ),
            pathField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            statusField.widthAnchor.constraint(equalTo: stack.widthAnchor),
            mascotView.widthAnchor.constraint(equalToConstant: 56),
            mascotView.heightAnchor.constraint(equalToConstant: 56),
        ])
    }

    private func spacer(height: CGFloat) -> NSView {
        let view = NSView()
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    private func refreshDestination(statusMessage: String? = nil) {
        Task { @MainActor [weak self] in
            await self?.loadDestination(statusMessage: statusMessage)
        }
    }

    private func loadDestination(statusMessage: String? = nil) async {
        setBusy(true)
        do {
            let bookmark = try await destinationFolderBookmarkStore.resolve()
            let destinationURL = bookmark?.url ?? defaultDestinationFolderURL
            currentDestinationFolderURL = destinationURL
            pathField.stringValue = destinationURL.path
            chooseButton.isEnabled = true
            openButton.isEnabled = true
            resetButton.isEnabled = bookmark != nil
            statusField.stringValue = statusMessage ?? statusTitle(
                for: bookmark
            )
        } catch {
            currentDestinationFolderURL = nil
            pathField.stringValue = "Nie udało się odczytać folderu"
            statusField.stringValue = String(describing: error)
            chooseButton.isEnabled = true
            openButton.isEnabled = false
            resetButton.isEnabled = true
        }
    }

    private func statusTitle(
        for bookmark: DestinationFolderBookmark?
    ) -> String {
        guard let bookmark else {
            return "Używany jest domyślny folder Recorduck."
        }
        if bookmark.isStale {
            return "Folder jest zapisany, ale system oznaczył bookmark jako przestarzały."
        }
        return "Używany jest wybrany folder."
    }

    private func setBusy(_ isBusy: Bool) {
        chooseButton.isEnabled = !isBusy
        openButton.isEnabled = !isBusy
        resetButton.isEnabled = !isBusy
        if isBusy {
            statusField.stringValue = "Sprawdzanie folderu..."
        }
    }

    @objc
    private func chooseDestinationFolder() {
        let panel = NSOpenPanel()
        panel.title = "Wybierz folder transkrypcji"
        panel.prompt = "Wybierz"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = panelDirectoryURL()

        guard panel.runModal() == .OK, let folderURL = panel.url else {
            return
        }

        saveDestinationFolder(folderURL)
    }

    private func saveDestinationFolder(_ folderURL: URL) {
        setBusy(true)
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            do {
                try await destinationFolderBookmarkStore.save(
                    folderURL: folderURL
                )
                await loadDestination(statusMessage: "Folder zapisany.")
            } catch {
                currentDestinationFolderURL = nil
                pathField.stringValue = folderURL.path
                statusField.stringValue = String(describing: error)
                chooseButton.isEnabled = true
                openButton.isEnabled = false
                resetButton.isEnabled = true
            }
        }
    }

    @objc
    private func resetDestinationFolder() {
        setBusy(true)
        Task { @MainActor [weak self] in
            guard let self else {
                return
            }
            do {
                try await destinationFolderBookmarkStore.clear()
                await loadDestination(
                    statusMessage: "Przywrócono folder domyślny."
                )
            } catch {
                statusField.stringValue = String(describing: error)
                chooseButton.isEnabled = true
                openButton.isEnabled = currentDestinationFolderURL != nil
                resetButton.isEnabled = true
            }
        }
    }

    @objc
    private func openDestinationFolder() {
        guard let folderURL = currentDestinationFolderURL else {
            return
        }
        do {
            try FileManager.default.createDirectory(
                at: folderURL,
                withIntermediateDirectories: true
            )
            NSWorkspace.shared.open(folderURL)
        } catch {
            statusField.stringValue = String(describing: error)
        }
    }

    private func panelDirectoryURL() -> URL? {
        guard let currentDestinationFolderURL else {
            return existingDirectory(for: defaultDestinationFolderURL)
        }
        return existingDirectory(for: currentDestinationFolderURL)
    }

    private func existingDirectory(for url: URL) -> URL? {
        var candidate = url
        while candidate.path != "/" {
            var isDirectory: ObjCBool = false
            if
                FileManager.default.fileExists(
                    atPath: candidate.path,
                    isDirectory: &isDirectory
                ),
                isDirectory.boolValue
            {
                return candidate
            }
            candidate = candidate.deletingLastPathComponent()
        }
        return nil
    }
}
