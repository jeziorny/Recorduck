import CoreAudio
import NagrywaczAudio
import NagrywaczAudioHAL
import XCTest

final class HardwareLaneSmokeTests: XCTestCase {
    func testCoreAudioCanEnumerateDeviceProperty() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0

        let status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        )

        XCTAssertEqual(status, noErr)
        XCTAssertGreaterThanOrEqual(
            dataSize,
            UInt32(MemoryLayout<AudioObjectID>.size)
        )
    }

    func testAudioHardwareProcessesHaveValidUniqueIdentifiers() throws {
        let processes = try AudioHardwareProcessEnumerator().processes()

        XCTAssertEqual(
            Set(processes.map(\.objectID)).count,
            processes.count
        )
        XCTAssertTrue(
            processes.allSatisfy {
                $0.objectID != kAudioObjectUnknown && $0.pid > 0
            }
        )
    }

    func testAudioPlayerAppearsAndDisappearsWithoutRestartingMonitor()
        async throws
    {
        let appeared = expectation(description: "audio player appeared in HAL")
        let disappeared = expectation(
            description: "audio player disappeared from HAL"
        )
        let probe = AudioProcessLifecycleProbe(
            appeared: appeared,
            disappeared: disappeared
        )
        let monitor = AudioHardwareProcessMonitor()
        try monitor.start { probe.observe($0) }
        defer { monitor.stop() }

        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [
            "--volume", "0",
            "--rate", "0.1",
            "/System/Library/Sounds/Funk.aiff",
        ]
        try player.run()
        probe.track(processID: player.processIdentifier)
        defer {
            if player.isRunning {
                player.terminate()
            }
        }

        await fulfillment(of: [appeared], timeout: 8)
        player.terminate()
        await fulfillment(of: [disappeared], timeout: 8)
    }

    func testOneHundredProcessTapCyclesLeaveNoHALObjects()
        async throws
    {
        let player = Process()
        player.executableURL = URL(fileURLWithPath: "/usr/bin/afplay")
        player.arguments = [
            "--volume", "0.001",
            "--rate", "0.1",
            "/System/Library/Sounds/Funk.aiff",
        ]
        try player.run()
        defer {
            if player.isRunning {
                player.terminate()
            }
        }

        let processObjectID = try await waitForProcessObjectID(
            pid: player.processIdentifier
        )
        let tapsBefore = try objectIDs(
            selector: kAudioHardwarePropertyTapList
        )
        let devicesBefore = try objectIDs(
            selector: kAudioHardwarePropertyDevices
        )
        let capture = PrivateProcessTapCapture()

        for _ in 0 ..< 100 {
            try capture.start(processObjectIDs: [processObjectID]) {
                _, _ in
            }
            try capture.stop()
        }

        try await waitForHALBaseline(
            taps: tapsBefore,
            devices: devicesBefore
        )
        XCTAssertEqual(capture.state, .idle)
    }

    private func waitForProcessObjectID(
        pid: Int32
    ) async throws -> AudioObjectID {
        let deadline = ContinuousClock.now + .seconds(8)
        let enumerator = AudioHardwareProcessEnumerator()
        while ContinuousClock.now < deadline {
            if
                let process = try enumerator.processes().first(
                    where: { $0.pid == pid }
                )
            {
                return process.objectID
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw HardwareTestError.processDidNotAppear(pid)
    }

    private func objectIDs(
        selector: AudioObjectPropertySelector
    ) throws -> Set<AudioObjectID> {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        var status = AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject),
            &address,
            0,
            nil,
            &dataSize
        )
        guard status == noErr else {
            throw HardwareTestError.coreAudio(status)
        }
        guard dataSize % UInt32(MemoryLayout<AudioObjectID>.size) == 0 else {
            throw HardwareTestError.invalidObjectListSize(dataSize)
        }
        var identifiers = [AudioObjectID](
            repeating: kAudioObjectUnknown,
            count: Int(dataSize)
                / MemoryLayout<AudioObjectID>.size
        )
        status = identifiers.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &dataSize,
                bytes.baseAddress!
            )
        }
        guard status == noErr else {
            throw HardwareTestError.coreAudio(status)
        }
        return Set(identifiers)
    }

    private func waitForHALBaseline(
        taps: Set<AudioObjectID>,
        devices: Set<AudioObjectID>
    ) async throws {
        let deadline = ContinuousClock.now + .seconds(10)
        while ContinuousClock.now < deadline {
            let currentTaps = try objectIDs(
                selector: kAudioHardwarePropertyTapList
            )
            let currentDevices = try objectIDs(
                selector: kAudioHardwarePropertyDevices
            )
            if currentTaps == taps, currentDevices == devices {
                return
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        throw HardwareTestError.objectsDidNotReturnToBaseline(
            taps: try objectIDs(
                selector: kAudioHardwarePropertyTapList
            ),
            devices: try objectIDs(
                selector: kAudioHardwarePropertyDevices
            )
        )
    }

}

private enum HardwareTestError: Error {
    case processDidNotAppear(Int32)
    case coreAudio(OSStatus)
    case invalidObjectListSize(UInt32)
    case objectsDidNotReturnToBaseline(
        taps: Set<AudioObjectID>,
        devices: Set<AudioObjectID>
    )
}

private final class AudioProcessLifecycleProbe: @unchecked Sendable {
    private let lock = NSLock()
    private let appeared: XCTestExpectation
    private let disappeared: XCTestExpectation
    private var processID: Int32?
    private var latestProcesses: [NagrywaczAudio.AudioHardwareProcess] = []
    private var didAppear = false
    private var didDisappear = false

    init(
        appeared: XCTestExpectation,
        disappeared: XCTestExpectation
    ) {
        self.appeared = appeared
        self.disappeared = disappeared
    }

    func track(processID: Int32) {
        let events = lock.withLock {
            self.processID = processID
            return pendingEvents()
        }
        fulfill(events)
    }

    func observe(
        _ result: Result<[NagrywaczAudio.AudioHardwareProcess], Error>
    ) {
        guard case let .success(processes) = result else {
            return
        }
        let events = lock.withLock {
            latestProcesses = processes
            return pendingEvents()
        }
        fulfill(events)
    }

    private func pendingEvents() -> (appeared: Bool, disappeared: Bool) {
        guard let processID else {
            return (false, false)
        }
        let isPresent = latestProcesses.contains { $0.pid == processID }
        let shouldAppear = isPresent && !didAppear
        if shouldAppear {
            didAppear = true
        }
        let shouldDisappear = !isPresent && didAppear && !didDisappear
        if shouldDisappear {
            didDisappear = true
        }
        return (shouldAppear, shouldDisappear)
    }

    private func fulfill(_ events: (appeared: Bool, disappeared: Bool)) {
        if events.appeared {
            appeared.fulfill()
        }
        if events.disappeared {
            disappeared.fulfill()
        }
    }
}
