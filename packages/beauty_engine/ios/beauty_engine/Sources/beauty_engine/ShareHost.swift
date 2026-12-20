import UIKit

/// 결과 사진 공유. iOS 는 앱을 콕 집어 보내는 공개 방법이 없어 바로가기 목록은 비우고,
/// 시스템 공유 창(UIActivityViewController)을 띄운다. 카카오톡·텔레그램·메시지·WhatsApp·Messenger·Instagram 이 거기 뜬다.
final class ShareHost: ShareHostApi {
  func installedTargets() throws -> [String] { [] }

  @MainActor
  func share(path: String, mime: String, target: String?) async throws -> Bool {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
      throw PigeonError(code: "decode", message: "file not found", details: nil)
    }
    guard let top = Self.topController() else {
      throw PigeonError(code: "noActivity", message: "no window", details: nil)
    }
    let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
    if let pop = vc.popoverPresentationController {
      pop.sourceView = top.view
      pop.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.maxY, width: 0, height: 0)
    }
    top.present(vc, animated: true)
    return true
  }

  @MainActor
  private static func topController() -> UIViewController? {
    let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .first { $0.activationState == .foregroundActive }
    var top = scene?.windows.first { $0.isKeyWindow }?.rootViewController
    while let presented = top?.presentedViewController { top = presented }
    return top
  }
}
