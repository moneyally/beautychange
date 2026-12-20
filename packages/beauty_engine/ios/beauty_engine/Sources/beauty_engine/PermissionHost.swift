import AVFoundation
import AppTrackingTransparency
import Photos
import UIKit
import UserNotifications

/// iOS 권한. Info.plist 의 사용 목적 문구는 bc_tool 이 ssot/permissions.yaml 에서 만든다.
final class PermissionHost: PermissionHostApi {
  func status(kind: PermissionKindMsg) async throws -> PermissionStateMsg {
    switch kind {
    case .camera: return Self.map(AVCaptureDevice.authorizationStatus(for: .video))
    case .microphone: return Self.map(AVCaptureDevice.authorizationStatus(for: .audio))
    case .photosFull: return Self.map(PHPhotoLibrary.authorizationStatus(for: .readWrite))
    case .photosAdd: return Self.map(PHPhotoLibrary.authorizationStatus(for: .addOnly))
    case .notifications:
      let settings = await UNUserNotificationCenter.current().notificationSettings()
      return Self.map(settings.authorizationStatus)
    case .tracking: return Self.map(ATTrackingManager.trackingAuthorizationStatus)
    }
  }

  func request(kind: PermissionKindMsg) async throws -> PermissionStateMsg {
    let current = try await status(kind: kind)
    // iOS 는 한 번 거부하면 시스템 창이 다시 뜨지 않는다. 앱이 설정 이동 안내를 띄운다.
    guard current == .denied else { return current }
    switch kind {
    case .camera: _ = await AVCaptureDevice.requestAccess(for: .video)
    case .microphone: _ = await AVCaptureDevice.requestAccess(for: .audio)
    case .photosFull: _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    case .photosAdd: _ = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
    case .notifications:
      _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [
        .alert, .badge, .sound,
      ])
    case .tracking:
      // 앱이 활성 상태일 때만 창이 뜬다 (Apple 문서). 호출 쪽이 전면 화면에서 부른다.
      _ = await ATTrackingManager.requestTrackingAuthorization()
    }
    return try await status(kind: kind)
  }

  func openAppSettings() throws -> Bool {
    guard let url = URL(string: UIApplication.openSettingsURLString) else { return false }
    DispatchQueue.main.async { UIApplication.shared.open(url) }
    return true
  }

  private static func map(_ s: AVAuthorizationStatus) -> PermissionStateMsg {
    switch s {
    case .authorized: return .granted
    case .notDetermined: return .denied
    case .denied: return .permanentlyDenied
    case .restricted: return .restricted
    @unknown default: return .denied
    }
  }

  private static func map(_ s: PHAuthorizationStatus) -> PermissionStateMsg {
    switch s {
    case .authorized: return .granted
    case .limited: return .limited
    case .notDetermined: return .denied
    case .denied: return .permanentlyDenied
    case .restricted: return .restricted
    @unknown default: return .denied
    }
  }

  private static func map(_ s: UNAuthorizationStatus) -> PermissionStateMsg {
    switch s {
    case .authorized, .provisional, .ephemeral: return .granted
    case .notDetermined: return .denied
    case .denied: return .permanentlyDenied
    @unknown default: return .denied
    }
  }

  private static func map(_ s: ATTrackingManager.AuthorizationStatus) -> PermissionStateMsg {
    switch s {
    case .authorized: return .granted
    case .notDetermined: return .denied
    case .denied: return .permanentlyDenied
    case .restricted: return .restricted
    @unknown default: return .denied
    }
  }
}
