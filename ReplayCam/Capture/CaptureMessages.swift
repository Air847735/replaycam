import AVFoundation

/// The texts the capture screen shows when the camera cannot start, is paused by
/// iOS, or runs at a lower frame rate than the one asked for.
nonisolated enum CaptureMessages {
    static let noCamera = "找不到相機"
    static let noVideoOutput = "無法建立影片輸出"
    /// The user was asked for camera access just now and said no.
    static let permissionRefused = "需要相機權限才能使用"

    /// What to tell the user when camera access is not available. Nil when access
    /// is granted or has not been asked for yet.
    static func permissionProblem(for status: AVAuthorizationStatus) -> String? {
        switch status {
        case .denied:     return "請到設定中開啟相機權限"
        case .restricted: return "相機權限受限"
        default:          return nil
        }
    }

    /// Whether the user can fix this problem on the app's page in the Settings app.
    static func isFixedInSettings(_ message: String) -> Bool {
        message == permissionRefused || message == permissionProblem(for: .denied)
    }

    /// Why iOS paused the camera, in the user's words.
    static func interruption(for reason: AVCaptureSession.InterruptionReason?) -> String {
        switch reason {
        case .videoDeviceNotAvailableInBackground:               return "App 在背景時相機會暫停"
        case .videoDeviceInUseByAnotherClient:                   return "相機正被其他 App 使用"
        case .videoDeviceNotAvailableWithMultipleForegroundApps: return "分割畫面時無法使用相機"
        case .videoDeviceNotAvailableDueToSystemPressure:        return "裝置過熱或負載過高，相機已暫停"
        default:                                                 return "相機暫時無法使用"
        }
    }

    /// The notice shown when the camera could not run at the requested frame rate.
    static func fpsNotice(requested: Int, actual: Int) -> String? {
        actual < requested ? "此鏡頭不支援 \(requested)fps，已改用 \(actual)fps" : nil
    }
}
