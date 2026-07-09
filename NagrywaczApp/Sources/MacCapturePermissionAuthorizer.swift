import AVFAudio
import Foundation
import NagrywaczCore

struct MacCapturePermissionAuthorizer: PermissionAuthorizing {
    func status(
        for permission: CapturePermission
    ) async -> AuthorizationStatus {
        switch permission {
        case .microphone:
            return microphoneStatus()
        case .systemAudio:
            return .notDetermined
        }
    }

    func request(
        _ permission: CapturePermission
    ) async -> AuthorizationStatus {
        switch permission {
        case .microphone:
            let granted = await withCheckedContinuation { continuation in
                AVAudioApplication.requestRecordPermission { granted in
                    continuation.resume(returning: granted)
                }
            }
            return granted ? .authorized : microphoneStatus()
        case .systemAudio:
            return .notDetermined
        }
    }

    private func microphoneStatus() -> AuthorizationStatus {
        switch AVAudioApplication.shared.recordPermission {
        case .undetermined:
            return .notDetermined
        case .denied:
            return .denied
        case .granted:
            return .authorized
        @unknown default:
            return .restricted
        }
    }
}
