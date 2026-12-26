import AVFoundation
import Flutter
import Foundation

/// 찍은 동영상에 카메라 느낌을 입혀 다시 굽는다 (ADR 0048).
///
/// AVFoundation 내보내기 + 직접 만든 합성기([VideoLookCompositor])가 프레임마다 Metal 셰이더를 돌린다.
/// 풀기·묶기는 기기의 하드웨어가 한다. 소리는 그대로 옮긴다.
final class VideoHost: VideoHostApi {
  private let flutter: VideoFlutterApi
  private let lock = NSLock()
  private var task: Task<VideoResultMsg, Error>?
  private var overlay: VideoOverlay?

  init(flutter: VideoFlutterApi) { self.flutter = flutter }

  func render(request: VideoRenderMsg) async throws -> VideoResultMsg {
    let source = URL(fileURLWithPath: request.sourcePath)
    guard FileManager.default.fileExists(atPath: source.path) else {
      throw PigeonError(code: "decode", message: "file not found", details: nil)
    }
    let over = request.overlayFps > 0 ? VideoOverlay(flutter: flutter, fps: request.overlayFps) : nil
    let work = Task { try await self.export(request, source: source, overlay: over) }
    let taken = lock.withLock { () -> Bool in
      if task != nil { return true }
      task = work
      overlay = over
      return false
    }
    if taken {
      work.cancel()
      throw PigeonError(code: "busy", message: "a video is already rendering", details: nil)
    }
    defer {
      lock.withLock {
        task = nil
        overlay = nil
      }
    }
    do {
      return try await work.value
    } catch {
      try? FileManager.default.removeItem(atPath: request.outPath)
      if work.isCancelled || error is CancellationError {
        throw PigeonError(code: "cancelled", message: nil, details: nil)
      }
      if let known = error as? PigeonError { throw known }
      throw PigeonError(code: "unknown", message: error.localizedDescription, details: nil)
    }
  }

  func clip(request: ClipMsg) async throws -> VideoResultMsg {
    try await Task.detached(priority: .userInitiated) { try await ClipWriter.write(request) }.value
  }

  func cancel() throws {
    lock.withLock {
      overlay?.stop()
      task?.cancel()
    }
  }

  private func export(_ request: VideoRenderMsg, source: URL, overlay: VideoOverlay?) async throws
    -> VideoResultMsg
  {
    try Task.checkCancellation()
    let asset = AVURLAsset(url: source)
    guard let video = try await asset.loadTracks(withMediaType: .video).first else {
      throw PigeonError(code: "decode", message: "no video track", details: nil)
    }
    // 쓸 구간. 영상 밖을 가리키면 있는 데까지만.
    let ms = { (v: Int64) in CMTime(value: v, timescale: 1000) }
    let all = try await video.load(.timeRange)
    let until = request.endMs > 0 ? all.start + ms(request.endMs) : all.end
    let whole = CMTimeRange(start: all.start + ms(request.startMs), end: until).intersection(all)
    guard whole.duration > .zero else {
      throw PigeonError(code: "decode", message: "empty range", details: nil)
    }
    let (natural, transform, rate) = try await video.load(
      .naturalSize, .preferredTransform, .nominalFrameRate)

    // 소리와 그림을 한 줄에 다시 담는다 (소리가 없으면 그림만).
    let mix = AVMutableComposition()
    guard let picture = mix.addMutableTrack(withMediaType: .video, preferredTrackID: 1) else {
      throw PigeonError(code: "unknown", message: "no composition track", details: nil)
    }
    try picture.insertTimeRange(whole, of: video, at: .zero)
    if request.sound, let sound = try await asset.loadTracks(withMediaType: .audio).first {
      let heard = try await sound.load(.timeRange)
      let both = heard.intersection(whole)
      if both.duration > .zero,
        let track = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)
      {
        try track.insertTimeRange(both, of: sound, at: both.start - whole.start)
      }
    }

    // 빠르기: 담은 줄을 통째로 늘이거나 줄인다. 소리는 높낮이를 지킨다 (아래 audioTimePitchAlgorithm).
    var length = whole.duration
    if request.speed != 1 {
      length = CMTimeMultiplyByFloat64(whole.duration, multiplier: 1 / request.speed)
      for track in mix.tracks {
        let had = track.timeRange
        track.scaleTimeRange(
          had, toDuration: CMTimeMultiplyByFloat64(had.duration, multiplier: 1 / request.speed))
      }
    }

    let look = try VideoLookRenderer(
      request: request, natural: natural, transform: transform, overlay: overlay)
    let steps = AVMutableVideoComposition()
    steps.customVideoCompositorClass = VideoLookCompositor.self
    steps.renderSize = CGSize(width: Int(request.width), height: Int(request.height))
    steps.frameDuration = CMTime(
      value: 1, timescale: request.maxFps > 0 ? CMTimeScale(request.maxFps) : 30)
    // 빠르기를 바꾸거나 원본이 [maxFps] 보다 촘촘하면(1초 60장 등) 원본의 장 시각을 따라가지 않고 위의 박자로 고르게.
    // 30장 영상은 30.02 처럼 적혀 있기도 해서 반 장은 봐준다.
    let tooMany = request.maxFps > 0 && rate > Float(request.maxFps) + 0.5
    steps.sourceTrackIDForFrameTiming =
      request.speed == 1 && !tooMany ? picture.trackID : kCMPersistentTrackID_Invalid
    steps.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
    steps.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
    steps.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
    steps.instructions = [
      VideoLookInstruction(
        timeRange: CMTimeRange(start: .zero, duration: length), trackID: picture.trackID,
        look: look)
    ]

    guard
      let session = AVAssetExportSession(
        asset: mix, presetName: AVAssetExportPresetHighestQuality)
    else {
      throw PigeonError(code: "unsupported", message: "no export session", details: nil)
    }
    session.videoComposition = steps
    session.audioTimePitchAlgorithm = .spectral
    session.shouldOptimizeForNetworkUse = true
    let out = URL(fileURLWithPath: request.outPath)
    try? FileManager.default.removeItem(at: out)
    try FileManager.default.createDirectory(
      at: out.deletingLastPathComponent(), withIntermediateDirectories: true)

    let flutter = self.flutter
    let progress = Task {
      for await state in session.states(updateInterval: 0.15) {
        if case .exporting(let p) = state { try? await flutter.onProgress(value: p.fractionCompleted) }
      }
    }
    defer { progress.cancel() }
    do {
      try await session.export(to: out, as: .mp4)
    } catch {
      try Task.checkCancellation()
      throw look.failure ?? error
    }
    return VideoResultMsg(
      path: out.path, width: request.width, height: request.height,
      durationMs: Int64((length.seconds * 1000).rounded()))
  }
}

/// 움직이는 겹침(얼굴 효과·반짝이) 그림을 앱(Dart)에 물어 온다. 합성 줄이 부르고 그동안 기다린다.
final class VideoOverlay: @unchecked Sendable {
  private let flutter: VideoFlutterApi
  private let fps: Int64
  private let lock = NSLock()
  private var stopped = false
  private var waiting: DispatchSemaphore?

  init(flutter: VideoFlutterApi, fps: Int64) {
    self.flutter = flutter
    self.fps = fps
  }

  /// 가장 가까운 칸 (버림으로 세면 어떤 프레임은 앞 칸과 겹쳐 멈칫한다).
  func step(_ time: CMTime) -> Int64 { Int64((time.seconds * Double(fps)).rounded()) }

  private final class Box: @unchecked Sendable {
    var result: Result<PixelsMsg, Error>?
  }

  func at(_ step: Int64) throws -> PixelsMsg? {
    let gate = DispatchSemaphore(value: 0)
    let go = lock.withLock { () -> Bool in
      if stopped { return false }
      waiting = gate
      return true
    }
    if !go { return nil }
    let box = Box()
    let ms = step * 1000 / fps
    let flutter = self.flutter
    Task { @MainActor in
      do { box.result = .success(try await flutter.overlayAt(timeMs: ms)) } catch {
        box.result = .failure(error)
      }
      gate.signal()
    }
    let timedOut = gate.wait(timeout: .now() + 10) == .timedOut
    let done = lock.withLock { () -> Bool in
      waiting = nil
      return stopped
    }
    if done { return nil }
    if timedOut { throw PigeonError(code: "unknown", message: "overlay timed out", details: nil) }
    return try box.result?.get()
  }

  func stop() {
    lock.withLock {
      stopped = true
      waiting?.signal()
    }
  }
}
