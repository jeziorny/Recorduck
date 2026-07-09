import Foundation

public struct RecordingSession:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public static let currentSchemaVersion = 1

    public let schemaVersion: Int
    public let id: UUID
    public let state: RecordingState
    public let startedAt: Date
    public let endedAt: Date?
    public let source: AudioSource
    public let microphone: AudioDevice
    public let tracks: [AudioTrack]
    public let processing: ProcessingConfiguration

    public init(
        schemaVersion: Int = RecordingSession.currentSchemaVersion,
        id: UUID,
        state: RecordingState,
        startedAt: Date,
        endedAt: Date?,
        source: AudioSource,
        microphone: AudioDevice,
        tracks: [AudioTrack],
        processing: ProcessingConfiguration
    ) {
        self.schemaVersion = schemaVersion
        self.id = id
        self.state = state
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.source = source
        self.microphone = microphone
        self.tracks = tracks
        self.processing = processing
    }
}

public extension RecordingSession {
    struct ProcessingConfiguration:
        Codable,
        Sendable,
        Equatable
    {
        public let locale: String
        public let preset: ModelPreset
        public let attempt: Int

        public init(
            locale: String,
            preset: ModelPreset,
            attempt: Int
        ) {
            self.locale = locale
            self.preset = preset
            self.attempt = attempt
        }
    }
}

public struct AudioSource:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public let id: String
    public let bundleIdentifier: String?
    public let displayName: String
    public let processObjectIDs: [UInt32]
    public let processIdentifiers: [Int32]

    public init(
        id: String,
        bundleIdentifier: String?,
        displayName: String,
        processObjectIDs: [UInt32] = [],
        processIdentifiers: [Int32] = []
    ) {
        self.id = id
        self.bundleIdentifier = bundleIdentifier
        self.displayName = displayName
        self.processObjectIDs = processObjectIDs
        self.processIdentifiers = processIdentifiers
    }
}

public struct AudioDevice:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public var id: String { deviceUID }

    public let deviceUID: String
    public let displayName: String

    public init(
        id: String,
        displayName: String
    ) {
        deviceUID = id
        self.displayName = displayName
    }

    public init(
        deviceUID: String,
        displayName: String
    ) {
        self.deviceUID = deviceUID
        self.displayName = displayName
    }
}

public struct AudioTrack:
    Codable,
    Sendable,
    Equatable,
    Identifiable
{
    public var id: Kind { kind }

    public let kind: Kind
    public let directoryName: String
    public let sampleRate: Int
    public let channelCount: Int
    public let format: Format

    public init(
        kind: Kind,
        directoryName: String,
        sampleRate: Int,
        channelCount: Int,
        format: Format
    ) {
        self.kind = kind
        self.directoryName = directoryName
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.format = format
    }
}

public extension AudioTrack {
    enum Kind:
        String,
        Codable,
        Sendable,
        Equatable,
        Hashable,
        CaseIterable
    {
        case microphone
        case remote
    }

    enum Format:
        String,
        Codable,
        Sendable,
        Equatable,
        Hashable
    {
        case pcmS16LE = "pcm_s16le"
    }

    static let microphonePCM16kMono = AudioTrack(
        kind: .microphone,
        directoryName: "mic",
        sampleRate: 16_000,
        channelCount: 1,
        format: .pcmS16LE
    )

    static let remotePCM16kMono = AudioTrack(
        kind: .remote,
        directoryName: "remote",
        sampleRate: 16_000,
        channelCount: 1,
        format: .pcmS16LE
    )
}
