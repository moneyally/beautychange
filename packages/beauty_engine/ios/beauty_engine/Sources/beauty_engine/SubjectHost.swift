import CoreVideo
import Flutter
import Vision

/// 사진에서 눈에 띄는 것 통째로 찾기 (Vision 전경 따기). 시뮬레이터는 이 기능이 없어 nil — 앱은 사람 지도로 대신한다.
final class SubjectHost: SubjectHostApi {
  func find(path: String) async throws -> SubjectMaskMsg? {
    await Task.detached(priority: .userInitiated) { Self.run(path) }.value
  }

  private static func run(_ path: String) -> SubjectMaskMsg? {
    let request = VNGenerateForegroundInstanceMaskRequest()
    let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path))
    guard (try? handler.perform([request])) != nil,
      let found = request.results?.first, !found.allInstances.isEmpty,
      let mask = try? found.generateScaledMaskForImage(
        forInstances: found.allInstances, from: handler)
    else { return nil }
    return bytes(of: mask)
  }

  /// 0~1 실수(또는 0~255 정수) 한 겹 → 0~255.
  private static func bytes(of mask: CVPixelBuffer) -> SubjectMaskMsg? {
    CVPixelBufferLockBaseAddress(mask, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(mask, .readOnly) }
    guard let base = CVPixelBufferGetBaseAddress(mask) else { return nil }
    let width = CVPixelBufferGetWidth(mask)
    let height = CVPixelBufferGetHeight(mask)
    let stride = CVPixelBufferGetBytesPerRow(mask)
    var out = [UInt8](repeating: 0, count: width * height)
    switch CVPixelBufferGetPixelFormatType(mask) {
    case kCVPixelFormatType_OneComponent32Float:
      for y in 0..<height {
        let row = base.advanced(by: y * stride).assumingMemoryBound(to: Float32.self)
        for x in 0..<width {
          out[y * width + x] = UInt8(max(0, min(255, row[x] * 255 + 0.5)))
        }
      }
    case kCVPixelFormatType_OneComponent8:
      for y in 0..<height {
        let row = base.advanced(by: y * stride).assumingMemoryBound(to: UInt8.self)
        for x in 0..<width { out[y * width + x] = row[x] }
      }
    default:
      return nil
    }
    return SubjectMaskMsg(
      width: Int64(width), height: Int64(height), values: FlutterStandardTypedData(bytes: Data(out)))
  }
}
