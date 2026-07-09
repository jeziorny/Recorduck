import Foundation

public actor PermissionCoordinator {
    private let authorizer: any PermissionAuthorizing

    public init(authorizer: any PermissionAuthorizing) {
        self.authorizer = authorizer
    }

    public func snapshot() async -> PermissionSnapshot {
        var statuses: [CapturePermission: AuthorizationStatus] = [:]
        for permission in CapturePermission.allCases {
            statuses[permission] = await authorizer.status(for: permission)
        }
        return PermissionSnapshot(statuses: statuses)
    }

    public func requestMissing() async -> PermissionSnapshot {
        var statuses: [CapturePermission: AuthorizationStatus] = [:]
        for permission in CapturePermission.allCases {
            let currentStatus = await authorizer.status(for: permission)
            if currentStatus == .notDetermined {
                statuses[permission] = await authorizer.request(permission)
            } else {
                statuses[permission] = currentStatus
            }
        }
        return PermissionSnapshot(statuses: statuses)
    }
}

public struct PermissionSnapshot:
    Sendable,
    Equatable
{
    public let statuses: [CapturePermission: AuthorizationStatus]

    public init(
        statuses: [CapturePermission: AuthorizationStatus]
    ) {
        self.statuses = statuses
    }

    public func status(
        for permission: CapturePermission
    ) -> AuthorizationStatus {
        statuses[permission] ?? .notDetermined
    }

    public var isAuthorized: Bool {
        CapturePermission.allCases.allSatisfy {
            status(for: $0) == .authorized
        }
    }

    public var requestablePermissions: [CapturePermission] {
        CapturePermission.allCases.filter {
            status(for: $0) == .notDetermined
        }
    }

    public var blockedPermissions: [CapturePermission] {
        CapturePermission.allCases.filter {
            let status = status(for: $0)
            return status == .denied || status == .restricted
        }
    }
}

public enum PermissionRemediation:
    String,
    Sendable,
    Equatable
{
    case none
    case requestInApp
    case openSystemSettings
    case unavailable
}

public extension AuthorizationStatus {
    var remediation: PermissionRemediation {
        switch self {
        case .notDetermined:
            .requestInApp
        case .denied:
            .openSystemSettings
        case .restricted:
            .unavailable
        case .authorized:
            .none
        }
    }
}
