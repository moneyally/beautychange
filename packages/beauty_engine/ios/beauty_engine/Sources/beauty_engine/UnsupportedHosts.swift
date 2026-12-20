import Foundation

/// GPU 엔진(AVFoundation + Metal + MediaPipe, 설계서 12·13장)이 들어오기 전의 자리.
private func unsupported() -> PigeonError {
  PigeonError(code: "unsupported", message: "이 빌드에는 카메라·렌더 엔진이 아직 없습니다", details: nil)
}

final class UnsupportedCameraHost: CameraHostApi {
  func open(config: CameraConfigMsg) async throws -> CameraSessionMsg { throw unsupported() }
  func switchLens(lens: LensMsg) async throws -> CameraSessionMsg { throw unsupported() }
  func setFilter(blend: FilterBlendMsg) throws { throw unsupported() }
  func setBeautyPlan(planJson: String) throws { throw unsupported() }
  func setFaceEffect(effectId: String?, glitter: Int64) throws { throw unsupported() }
  func setZoom(ratio: Double) throws { throw unsupported() }
  func setFocusPoint(x: Double, y: Double) throws { throw unsupported() }
  func capture() async throws -> CaptureResultMsg { throw unsupported() }
  func close() async throws {}
  func events() -> AsyncThrowingStream<EngineEventMsg, Error> { AsyncThrowingStream { $0.finish() } }
}

final class UnsupportedRenderHost: RenderHostApi {
  func openPreview(sourcePath: String, maxLongEdge: Int64) async throws -> PreviewMsg {
    throw unsupported()
  }
  func updatePreview(textureId: Int64, planJson: String) async throws { throw unsupported() }
  func closePreview(textureId: Int64) async throws {}
  func export(request: ExportRequestMsg) async throws -> ExportResultMsg { throw unsupported() }
}
