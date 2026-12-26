import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    Self.keepOutOfBackup()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  /// 앱 지원 폴더(사진 원본·AI 결과·저장본·앱 DB 가 모두 이 아래)를 통째로 iCloud·컴퓨터 백업에서 뺀다
  /// (개인정보 처리방침 제1조 2항, ADR 0069). 앱이 DB 를 열기 전에, 켤 때마다 다시 건다 — 파일 작업이 표시를 되돌릴 수 있다.
  /// https://developer.apple.com/documentation/foundation/urlresourcevalues/isexcludedfrombackup
  private static func keepOutOfBackup() {
    guard
      var dir = try? FileManager.default.url(
        for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    else { return }
    var values = URLResourceValues()
    values.isExcludedFromBackup = true
    // 못 걸면 다음에 켤 때 다시 한다 (앱을 못 켜게 할 일은 아니다).
    try? dir.setResourceValues(values)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }
}
