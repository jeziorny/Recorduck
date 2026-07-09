import NagrywaczCore

public actor FakePermissionAuthorizer: PermissionAuthorizing {
    private var statuses: [CapturePermission: AuthorizationStatus]
    private var requestResults: [CapturePermission: AuthorizationStatus]
    private var requests: [CapturePermission] = []

    public init(
        statuses: [CapturePermission: AuthorizationStatus] = [:],
        requestResults: [CapturePermission: AuthorizationStatus] = [:]
    ) {
        self.statuses = statuses
        self.requestResults = requestResults
    }

    public var requestedPermissions: [CapturePermission] {
        requests
    }

    public func setResult(
        _ status: AuthorizationStatus,
        for permission: CapturePermission
    ) {
        requestResults[permission] = status
    }

    public func status(
        for permission: CapturePermission
    ) -> AuthorizationStatus {
        statuses[permission] ?? .notDetermined
    }

    public func request(
        _ permission: CapturePermission
    ) -> AuthorizationStatus {
        requests.append(permission)
        let result = requestResults[permission]
            ?? statuses[permission]
            ?? .notDetermined
        statuses[permission] = result
        return result
    }
}
