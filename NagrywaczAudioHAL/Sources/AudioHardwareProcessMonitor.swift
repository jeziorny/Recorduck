import CoreAudio
import Foundation
import NagrywaczAudio

public protocol AudioHardwareProcessEnumerating: Sendable {
    func processes() throws -> [NagrywaczAudio.AudioHardwareProcess]
}

public protocol AudioProcessListChangeListening: AnyObject, Sendable {
    func start(_ handler: @escaping @Sendable () -> Void) throws
    func stop()
}

public final class AudioHardwareProcessMonitor: @unchecked Sendable {
    public typealias Update = Result<
        [NagrywaczAudio.AudioHardwareProcess],
        Error
    >

    private let enumerator: any AudioHardwareProcessEnumerating
    private let changeListener: any AudioProcessListChangeListening
    private let lock = NSLock()
    private var updateHandler: (@Sendable (Update) -> Void)?

    public convenience init() {
        self.init(
            enumerator: AudioHardwareProcessEnumerator(),
            changeListener: CoreAudioProcessListChangeListener()
        )
    }

    public init(
        enumerator: any AudioHardwareProcessEnumerating,
        changeListener: any AudioProcessListChangeListening
    ) {
        self.enumerator = enumerator
        self.changeListener = changeListener
    }

    deinit {
        stop()
    }

    public func start(
        _ handler: @escaping @Sendable (Update) -> Void
    ) throws {
        try lock.withLock {
            guard updateHandler == nil else {
                throw AudioHardwareProcessMonitorError.alreadyStarted
            }
            updateHandler = handler
        }

        do {
            try changeListener.start { [weak self] in
                self?.refresh()
            }
        } catch {
            lock.withLock { updateHandler = nil }
            throw error
        }

        refresh()
    }

    public func stop() {
        let wasStarted = lock.withLock {
            let wasStarted = updateHandler != nil
            updateHandler = nil
            return wasStarted
        }
        if wasStarted {
            changeListener.stop()
        }
    }

    private func refresh() {
        let result = Result { try enumerator.processes() }
        let handler = lock.withLock { updateHandler }
        handler?(result)
    }
}

public enum AudioHardwareProcessMonitorError: Error, Sendable, Equatable {
    case alreadyStarted
}

public final class CoreAudioProcessListChangeListener:
    AudioProcessListChangeListening,
    @unchecked Sendable
{
    private let queue: DispatchQueue
    private let lock = NSLock()
    private var listenerBlock: AudioObjectPropertyListenerBlock?

    public init(
        queue: DispatchQueue = DispatchQueue(
            label: "pl.jakubjeziorny.Recorduck.audio-process-list"
        )
    ) {
        self.queue = queue
    }

    deinit {
        stop()
    }

    public func start(
        _ handler: @escaping @Sendable () -> Void
    ) throws {
        try lock.withLock {
            guard listenerBlock == nil else {
                throw CoreAudioProcessListChangeListenerError.alreadyStarted
            }

            var address = Self.processListAddress
            let block: AudioObjectPropertyListenerBlock = { _, _ in
                handler()
            }
            let status = AudioObjectAddPropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                queue,
                block
            )
            guard status == noErr else {
                throw CoreAudioProcessListChangeListenerError.coreAudio(status)
            }
            listenerBlock = block
        }
    }

    public func stop() {
        lock.withLock {
            guard let listenerBlock else {
                return
            }
            var address = Self.processListAddress
            AudioObjectRemovePropertyListenerBlock(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                queue,
                listenerBlock
            )
            self.listenerBlock = nil
        }
    }

    private static var processListAddress: AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
    }
}

public enum CoreAudioProcessListChangeListenerError:
    Error,
    Sendable,
    Equatable
{
    case alreadyStarted
    case coreAudio(OSStatus)
}
