import AVFoundation
import Flutter
import Foundation

/// 앨범 영상을 훑으며 장면을 작게 줄여 앱(Dart)에 차례로 넘긴다 (얼굴 찾기, ADR 0065).
///
/// 시각마다 새로 찾아가지 않고 앞에서부터 한 번에 푼다. 줄이는 일은 기기가 풀면서 같이 한다.
/// 앱이 답할 때까지 기다려서 장면이 쌓이지 않는다.
final class VideoScan: VideoScanHostApi {
  private let flutter: VideoScanFlutterApi

  init(flutter: VideoScanFlutterApi) { self.flutter = flutter }

  func scan(request: VideoScanMsg) async throws -> Int64 {
    let asset = AVURLAsset(url: URL(fileURLWithPath: request.sourcePath))
    do {
      guard let track = try await asset.loadTracks(withMediaType: .video).first else {
        throw PigeonError(code: "decode", message: "no video track", details: nil)
      }
      let (size, transform) = try await track.load(.naturalSize, .preferredTransform)
      let k = min(1, CGFloat(request.longEdge) / max(size.width, size.height, 1))
      let output = AVAssetReaderTrackOutput(
        track: track,
        outputSettings: [
          kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
          kCVPixelBufferWidthKey as String: Int(size.width * k) & ~1,
          kCVPixelBufferHeightKey as String: Int(size.height * k) & ~1,
        ])
      output.alwaysCopiesSampleData = false
      let reader = try AVAssetReader(asset: asset)
      let start = CMTime(value: request.startMs, timescale: 1000)
      let end = CMTime(value: request.endMs, timescale: 1000)
      reader.timeRange = CMTimeRange(start: start, end: end)
      reader.add(output)
      guard reader.startReading() else {
        throw reader.error ?? PigeonError(code: "decode", message: "cannot read", details: nil)
      }
      defer { reader.cancelReading() }
      let turn = Int64((atan2(transform.b, transform.a) * 180 / .pi).rounded())
      let step = 1 / Double(max(request.fps, 1))
      // 원하는 때와 가장 가까운 장면 (30장짜리 영상의 반 장 어긋남까지 봐준다. 더 봐주면 늘 앞 장면이 걸린다).
      let slack = min(step / 2, 0.017)
      var next = start.seconds
      var sent: Int64 = 0
      while let sample = output.copyNextSampleBuffer() {
        let at = CMSampleBufferGetPresentationTimeStamp(sample).seconds
        // 반 칸까지 이른 장면은 그 칸으로 친다.
        guard at + slack >= next, let image = CMSampleBufferGetImageBuffer(sample) else { continue }
        while next <= at + slack { next += step }
        sent += 1
        let scene = Self.scene(image, at: at, rotation: (turn % 360 + 360) % 360)
        if try await !flutter.sceneAt(scene: scene) { return sent }
      }
      if reader.status == .failed {
        throw reader.error ?? PigeonError(code: "decode", message: "cannot read", details: nil)
      }
      return sent
    } catch let known as PigeonError {
      throw known
    } catch {
      throw PigeonError(code: "decode", message: error.localizedDescription, details: nil)
    }
  }

  private static func scene(_ image: CVPixelBuffer, at: Double, rotation: Int64) -> VideoSceneMsg {
    CVPixelBufferLockBaseAddress(image, .readOnly)
    defer { CVPixelBufferUnlockBaseAddress(image, .readOnly) }
    let row = CVPixelBufferGetBytesPerRow(image)
    let height = CVPixelBufferGetHeight(image)
    let bytes = CVPixelBufferGetBaseAddress(image).map { Data(bytes: $0, count: row * height) } ?? Data()
    return VideoSceneMsg(
      timeMs: Int64((at * 1000).rounded()), width: Int64(CVPixelBufferGetWidth(image)),
      height: Int64(height), bytesPerRow: Int64(row), rotation: rotation, bgra: true,
      bytes: FlutterStandardTypedData(bytes: bytes))
  }
}
