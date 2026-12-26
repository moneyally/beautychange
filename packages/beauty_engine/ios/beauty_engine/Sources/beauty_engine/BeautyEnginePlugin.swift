import Flutter
import UIKit

/// 엔진 플러그인 진입점. 채널 계약은 pigeons/engine_api.dart 가 원본이다.
///
/// 권한·사진 저장·보관함 읽기는 실제 구현, 카메라·렌더는 GPU 엔진이 들어올 때까지 `unsupported` 오류를 돌려준다.
public final class BeautyEnginePlugin: NSObject, FlutterPlugin {
  private let permissions = PermissionHost()
  private let camera = UnsupportedCameraHost()
  private let render = UnsupportedRenderHost()
  private let media = MediaHost()
  private let gallery = GalleryHost()
  private let share = ShareHost()
  private let device = DeviceHost()
  private let subject = SubjectHost()
  private var video: VideoHost?
  private var scan: VideoScan?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = BeautyEnginePlugin()
    let messenger = registrar.messenger()
    PermissionHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.permissions)
    CameraHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.camera)
    RenderHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.render)
    MediaHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.media)
    GalleryHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.gallery)
    ShareHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.share)
    DeviceHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.device)
    SubjectHostApiSetup.setUp(binaryMessenger: messenger, api: plugin.subject)
    let video = VideoHost(flutter: VideoFlutterApi(binaryMessenger: messenger))
    plugin.video = video
    VideoHostApiSetup.setUp(binaryMessenger: messenger, api: video)
    let scan = VideoScan(flutter: VideoScanFlutterApi(binaryMessenger: messenger))
    plugin.scan = scan
    VideoScanHostApiSetup.setUp(binaryMessenger: messenger, api: scan)
    registrar.publish(plugin)
  }
}
