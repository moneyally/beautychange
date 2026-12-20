import Flutter
import UIKit

/// 엔진 플러그인 진입점. 채널 계약은 pigeons/engine_api.dart 가 원본이다.
///
/// 권한은 실제 구현, 카메라·렌더는 GPU 엔진이 들어올 때까지 `unsupported` 오류를 돌려준다.
public final class BeautyEnginePlugin: NSObject, FlutterPlugin {
  private let permissions = PermissionHost()
  private let camera = UnsupportedCameraHost()
  private let render = UnsupportedRenderHost()

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = BeautyEnginePlugin()
    let messenger = registrar.messenger()
    PermissionHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.permissions)
    CameraHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.camera)
    RenderHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.render)
    registrar.publish(plugin)
  }
}
