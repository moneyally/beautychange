import AVFoundation
import Foundation

/// 카메라 장면(NV12)을 정한 차례대로 H.264 로 묶는다 (왔다갔다 찍기, ADR 0063).
///
/// 장면 파일은 메모리처럼 읽는다(mappedIfSafe) — 스무 장 넘는 그림을 한꺼번에 들고 있지 않는다.
enum ClipWriter {
  static func write(_ r: ClipMsg) async throws -> VideoResultMsg {
    let (w, h, fps) = (Int(r.width), Int(r.height), Int32(r.fps))
    let one = w * h * 3 / 2
    let frames = try? Data(contentsOf: URL(fileURLWithPath: r.framesPath), options: .mappedIfSafe)
    let order = r.order.data.withUnsafeBytes { Array($0.bindMemory(to: Int32.self)).map(Int.init) }
    guard let frames, w % 2 == 0, h % 2 == 0, fps > 0, !order.isEmpty,
      order.allSatisfy({ $0 >= 0 && ($0 + 1) * one <= frames.count })
    else { throw PigeonError(code: "decode", message: "bad frames", details: nil) }

    let out = URL(fileURLWithPath: r.outPath)
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.createDirectory(
      at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
    let writer = try AVAssetWriter(outputURL: out, fileType: .mp4)
    let input = AVAssetWriterInput(
      mediaType: .video,
      outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264,
        AVVideoWidthKey: w,
        AVVideoHeightKey: h,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Int(r.bitrate)],
        AVVideoColorPropertiesKey: [
          AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
          AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
          AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
        ],
      ])
    input.expectsMediaDataInRealTime = false
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(
      assetWriterInput: input,
      sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String:
          kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
        kCVPixelBufferWidthKey as String: w,
        kCVPixelBufferHeightKey as String: h,
        kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
      ])
    writer.add(input)
    guard writer.startWriting() else { throw failed(writer) }
    writer.startSession(atSourceTime: .zero)
    do {
      for (k, frame) in order.enumerated() {
        while !input.isReadyForMoreMediaData {
          try Task.checkCancellation()
          guard writer.status == .writing else { throw failed(writer) }
          try await Task.sleep(nanoseconds: 2_000_000)
        }
        var buffer: CVPixelBuffer?
        guard let pool = adaptor.pixelBufferPool,
          CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer) == kCVReturnSuccess, let buffer
        else { throw failed(writer) }
        fill(buffer, from: frames, at: frame * one, width: w, height: h)
        guard adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(k), timescale: fps))
        else { throw failed(writer) }
      }
      input.markAsFinished()
      writer.endSession(atSourceTime: CMTime(value: CMTimeValue(order.count), timescale: fps))
      await writer.finishWriting()
      guard writer.status == .completed else { throw failed(writer) }
    } catch {
      if writer.status == .writing { writer.cancelWriting() }
      try? FileManager.default.removeItem(at: out)
      throw error
    }
    return VideoResultMsg(
      path: r.outPath, width: r.width, height: r.height,
      durationMs: Int64(order.count) * 1000 / Int64(fps))
  }

  private static func failed(_ writer: AVAssetWriter) -> PigeonError {
    PigeonError(code: "unknown", message: writer.error?.localizedDescription ?? "writer", details: nil)
  }

  /// 밝기 한 판, 색 한 판 — 줄 간격이 다를 수 있어 줄마다 옮긴다.
  private static func fill(
    _ buffer: CVPixelBuffer, from frames: Data, at start: Int, width: Int, height: Int
  ) {
    CVPixelBufferLockBaseAddress(buffer, [])
    defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
    frames.withUnsafeBytes { raw in
      var from = raw.baseAddress!.advanced(by: start)
      for (plane, rows) in [(0, height), (1, height / 2)] {
        guard let to = CVPixelBufferGetBaseAddressOfPlane(buffer, plane) else { return }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(buffer, plane)
        for y in 0..<rows {
          memcpy(to.advanced(by: y * stride), from, width)
          from = from.advanced(by: width)
        }
      }
    }
  }
}
