import Foundation
import Testing
@testable import NagrywaczCore

@Suite("Permission coordinator")
struct PermissionCoordinatorTests {
    @Test("Snapshot aggregates microphone and system audio statuses")
    func snapshotAggregatesRequiredPermissions() async {
        let authorizer = FakePermissionAuthorizer(
            statuses: [
                .microphone: .authorized,
                .systemAudio: .denied,
            ]
        )
        let coordinator = PermissionCoordinator(authorizer: authorizer)

        let snapshot = await coordinator.snapshot()

        #expect(snapshot.status(for: .microphone) == .authorized)
        #expect(snapshot.status(for: .systemAudio) == .denied)
        #expect(snapshot.isAuthorized == false)
        #expect(snapshot.blockedPermissions == [.systemAudio])
        #expect(snapshot.requestablePermissions == [])
    }

    @Test("Permission UI actions are deterministic for every status")
    func permissionUIActionsAreDeterministic() {
        #expect(AuthorizationStatus.notDetermined.remediation == .requestInApp)
        #expect(AuthorizationStatus.denied.remediation == .openSystemSettings)
        #expect(AuthorizationStatus.restricted.remediation == .unavailable)
        #expect(AuthorizationStatus.authorized.remediation == .none)
    }

    @Test("Request missing asks only not determined permissions")
    func requestMissingAsksOnlyNotDeterminedPermissions() async {
        let authorizer = FakePermissionAuthorizer(
            statuses: [
                .microphone: .notDetermined,
                .systemAudio: .denied,
            ],
            requestResults: [
                .microphone: .authorized,
                .systemAudio: .authorized,
            ]
        )
        let coordinator = PermissionCoordinator(authorizer: authorizer)

        let snapshot = await coordinator.requestMissing()

        #expect(snapshot.status(for: .microphone) == .authorized)
        #expect(snapshot.status(for: .systemAudio) == .denied)
        #expect(snapshot.isAuthorized == false)
        #expect(await authorizer.requestedPermissions() == [.microphone])
    }

    @Test("Ensure authorized returns true only when all permissions are granted")
    func ensureAuthorizedReflectsAllRequiredPermissions() async {
        let granted = PermissionSnapshot(
            statuses: [
                .microphone: .authorized,
                .systemAudio: .authorized,
            ]
        )
        let partial = PermissionSnapshot(
            statuses: [
                .microphone: .authorized,
                .systemAudio: .restricted,
            ]
        )

        #expect(granted.isAuthorized)
        #expect(!partial.isAuthorized)
        #expect(partial.blockedPermissions == [.systemAudio])
    }
}

private actor FakePermissionAuthorizer: PermissionAuthorizing {
    private var statuses: [CapturePermission: AuthorizationStatus]
    private let requestResults: [CapturePermission: AuthorizationStatus]
    private var requests: [CapturePermission] = []

    init(
        statuses: [CapturePermission: AuthorizationStatus],
        requestResults: [CapturePermission: AuthorizationStatus] = [:]
    ) {
        self.statuses = statuses
        self.requestResults = requestResults
    }

    func status(
        for permission: CapturePermission
    ) async -> AuthorizationStatus {
        statuses[permission] ?? .notDetermined
    }

    func request(
        _ permission: CapturePermission
    ) async -> AuthorizationStatus {
        requests.append(permission)
        let result = requestResults[permission] ?? statuses[permission]
            ?? .notDetermined
        statuses[permission] = result
        return result
    }

    func requestedPermissions() -> [CapturePermission] {
        requests
    }
}
