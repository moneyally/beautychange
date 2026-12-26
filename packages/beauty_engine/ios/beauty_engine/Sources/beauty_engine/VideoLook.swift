import AVFoundation
import CoreVideo
import Flutter
import Foundation
import Metal

/// 동영상 한 편에 입힐 느낌 (셰이더: gen/VideoLookShader.g.swift, 원본은 shaders/video_look.frag.in).
final class VideoLookRenderer: @unchecked Sendable {
  private let device: MTLDevice
  private let queue: MTLCommandQueue
  private let pipeline: MTLRenderPipelineState
  private let linear: MTLSamplerState
  private let nearest: MTLSamplerState
  private let cache: CVMetalTextureCache
  private let overlay: VideoOverlay?
  private var overlayStep: Int64 = -1
  /// 셰이더 texture 2~8 번 자리.
  private var textures: [Int: MTLTexture] = [:]
  /// Params 묶음 (vec4 아홉 개 + 눈 여섯) — 셰이더 선언 순서.
  private var params: [Float]
  /// 눈 크기: 칸마다 눈 여섯 × 4.
  private let eyes: [Float]
  private let eyesFps: Double
  private static let eyesAt = 36
  private static let eyeCell = 24
  private let lock = NSLock()
  private var _failure: Error?

  /// 내보내기가 실패로 끝났을 때 진짜 까닭.
  var failure: Error? { lock.withLock { _failure } }

  init(
    request: VideoRenderMsg, natural: CGSize, transform: CGAffineTransform, overlay: VideoOverlay?
  ) throws {
    guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
      throw PigeonError(code: "unsupported", message: "no Metal device", details: nil)
    }
    self.device = device
    self.queue = queue
    self.overlay = overlay
    let library = try device.makeLibrary(
      source: VideoLookShader.source + "\n" + Self.vertex, options: nil)
    let d = MTLRenderPipelineDescriptor()
    d.vertexFunction = library.makeFunction(name: "videoLookVertex")
    d.fragmentFunction = library.makeFunction(name: "videoLook")
    d.colorAttachments[0].pixelFormat = .bgra8Unorm
    pipeline = try device.makeRenderPipelineState(descriptor: d)
    func sampler(_ filter: MTLSamplerMinMagFilter) throws -> MTLSamplerState {
      let s = MTLSamplerDescriptor()
      s.minFilter = filter
      s.magFilter = filter
      s.sAddressMode = .clampToEdge
      s.tAddressMode = .clampToEdge
      guard let made = device.makeSamplerState(descriptor: s) else {
        throw PigeonError(code: "gpu_lost", message: "no sampler", details: nil)
      }
      return made
    }
    linear = try sampler(.linear)
    nearest = try sampler(.nearest)
    var made: CVMetalTextureCache?
    CVMetalTextureCacheCreate(nil, nil, device, nil, &made)
    guard let made else {
      throw PigeonError(code: "gpu_lost", message: "no texture cache", details: nil)
    }
    cache = made

    let v: [Float] = request.params.doubles.map(Float.init)
    let c: [Float] = request.crop.doubles.map(Float.init)
    let inner: [Float] = request.inner.doubles.map(Float.init)
    guard v.count == 17, c.count == 4, inner.count == 4 else {
      throw PigeonError(code: "decode", message: "bad params", details: nil)
    }
    // 파일에 '돌려서 보기' 표시가 있으면 읽는 자리를 거꾸로 돌린다 (카메라 플러그인 파일은 이미 바로 서 있다).
    let box = CGRect(origin: .zero, size: natural).applying(transform)
    let back = transform.concatenating(
      CGAffineTransform(translationX: -box.minX, y: -box.minY)
    ).inverted()
    /// 바로 선 자리(0~1) → 파일에 담긴 자리(0~1).
    func stored(_ x: Float, _ y: Float) -> (Float, Float) {
      let p = CGPoint(x: CGFloat(x) * box.width, y: CGFloat(y) * box.height).applying(back)
      return (Float(p.x / natural.width), Float(p.y / natural.height))
    }
    // 거울이면 오른쪽에서 왼쪽으로 읽는다. Metal 그림은 위가 0 이라 위아래는 그대로.
    let x0 = request.mirror ? c[0] + c[2] : c[0]
    let x1 = request.mirror ? c[0] : c[0] + c[2]
    let o = stored(x0, c[1])
    let r = stored(x1, c[1])
    let d0 = stored(x0, c[1] + c[3])
    params = [Float(request.width) * inner[2], Float(request.height) * inner[3], v[0], v[16]]
    params += [o.0, o.1, r.0 - o.0, r.1 - o.1]
    params += [d0.0 - o.0, d0.1 - o.1, 0, 0]
    params += v[1..<5]
    params += v[5..<9]
    params += v[9..<13]
    params += [v[13], v[14], v[15], 0]
    params += [1 / Float(request.tone.width), 1 / Float(request.stamp.width), 0.5, 0]
    params += inner
    eyes = request.eyes.doubles.map(Float.init)
    eyesFps = Double(request.eyesFps)
    params += [Float](repeating: 0, count: Self.eyeCell)

    let plain = PixelsMsg(
      width: 2, height: 1,
      rgba: FlutterStandardTypedData(bytes: Data([0, 0, 0, 255, 255, 255, 255, 255])))
    for (slot, p) in [
      (2, request.lut), (3, request.dodge), (4, request.tone), (5, request.stamp), (6, plain),
      (7, request.grainGray), (8, request.grainColor),
    ] {
      textures[slot] = try texture(p)
    }
  }

  private func texture(_ p: PixelsMsg) throws -> MTLTexture {
    let w = Int(p.width)
    let h = Int(p.height)
    let d = MTLTextureDescriptor.texture2DDescriptor(
      pixelFormat: .rgba8Unorm, width: w, height: h, mipmapped: false)
    d.usage = .shaderRead
    guard p.rgba.data.count >= w * h * 4, let t = device.makeTexture(descriptor: d) else {
      throw PigeonError(code: "gpu_lost", message: "no texture", details: nil)
    }
    p.rgba.data.withUnsafeBytes { raw in
      if let base = raw.baseAddress {
        t.replace(
          region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: base, bytesPerRow: w * 4)
      }
    }
    return t
  }

  private func wrap(_ buffer: CVPixelBuffer) -> CVMetalTexture? {
    var out: CVMetalTexture?
    CVMetalTextureCacheCreateTextureFromImage(
      nil, cache, buffer, nil, .bgra8Unorm, CVPixelBufferGetWidth(buffer),
      CVPixelBufferGetHeight(buffer), 0, &out)
    return out
  }

  /// [input] 프레임을 그려 [output] 에 쓴다. 합성 줄 하나에서 차례로만 부른다.
  func draw(_ input: CVPixelBuffer, to output: CVPixelBuffer, at time: CMTime) throws {
    do {
      if let overlay {
        let step = overlay.step(time)
        if step != overlayStep {
          overlayStep = step
          if let p = try overlay.at(step) {
            textures[6] = try texture(p)
            params[30] = 1 / Float(p.width)
          }
        }
      }
      let cells = eyes.count / Self.eyeCell
      if cells > 0 {
        let cell = min(max(Int((time.seconds * eyesFps).rounded()), 0), cells - 1) * Self.eyeCell
        params.replaceSubrange(
          Self.eyesAt..<Self.eyesAt + Self.eyeCell, with: eyes[cell..<cell + Self.eyeCell])
      }
      params[27] = Float(Int(time.seconds * 12) % 240)
      // CVMetalTexture 는 그리기가 끝날 때까지 쥐고 있어야 한다.
      guard let from = wrap(input), let to = wrap(output),
        let src = CVMetalTextureGetTexture(from), let dst = CVMetalTextureGetTexture(to),
        let commands = queue.makeCommandBuffer()
      else { throw PigeonError(code: "gpu_lost", message: "no frame texture", details: nil) }
      let pass = MTLRenderPassDescriptor()
      pass.colorAttachments[0].texture = dst
      pass.colorAttachments[0].loadAction = .dontCare
      pass.colorAttachments[0].storeAction = .store
      guard let e = commands.makeRenderCommandEncoder(descriptor: pass) else {
        throw PigeonError(code: "gpu_lost", message: "no encoder", details: nil)
      }
      e.setRenderPipelineState(pipeline)
      e.setFragmentBytes(params, length: params.count * MemoryLayout<Float>.stride, index: 0)
      e.setFragmentTexture(src, index: 1)
      e.setFragmentSamplerState(linear, index: 1)
      for (slot, t) in textures {
        e.setFragmentTexture(t, index: slot)
        // 색표와 알갱이는 칸 한가운데를 그대로 읽는다.
        e.setFragmentSamplerState([2, 7, 8].contains(slot) ? nearest : linear, index: slot)
      }
      e.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
      e.endEncoding()
      commands.commit()
      commands.waitUntilCompleted()
      if let error = commands.error { throw error }
      withExtendedLifetime((from, to)) {}
    } catch {
      lock.withLock { if _failure == nil { _failure = error } }
      throw error
    }
  }

  private static let vertex = """
    struct VideoLookVertex { float4 at [[position]]; float2 vPos [[user(locn0)]]; };
    vertex VideoLookVertex videoLookVertex(uint id [[vertex_id]]) {
      float2 p = float2(id & 1, id >> 1);
      VideoLookVertex out;
      out.at = float4(p.x * 2.0 - 1.0, 1.0 - p.y * 2.0, 0.0, 1.0);
      out.vPos = p;
      return out;
    }
    """
}

final class VideoLookInstruction: NSObject, AVVideoCompositionInstructionProtocol {
  let timeRange: CMTimeRange
  let enablePostProcessing = false
  let containsTweening = true
  let requiredSourceTrackIDs: [NSValue]?
  let passthroughTrackID = kCMPersistentTrackID_Invalid
  let trackID: CMPersistentTrackID
  let look: VideoLookRenderer

  init(timeRange: CMTimeRange, trackID: CMPersistentTrackID, look: VideoLookRenderer) {
    self.timeRange = timeRange
    self.trackID = trackID
    self.look = look
    requiredSourceTrackIDs = [NSNumber(value: trackID)]
  }
}

final class VideoLookCompositor: NSObject, AVVideoCompositing {
  private let queue = DispatchQueue(label: "beautychange.video.look")
  private let lock = NSLock()
  private var cancelled = false

  private static let pixels: [String: any Sendable] = [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
    kCVPixelBufferMetalCompatibilityKey as String: true,
  ]
  var sourcePixelBufferAttributes: [String: any Sendable]? { Self.pixels }
  var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { Self.pixels }

  func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

  func startRequest(_ request: AVAsynchronousVideoCompositionRequest) {
    lock.withLock { cancelled = false }
    queue.async {
      if self.lock.withLock({ self.cancelled }) {
        request.finishCancelledRequest()
        return
      }
      guard let step = request.videoCompositionInstruction as? VideoLookInstruction,
        let input = request.sourceFrame(byTrackID: step.trackID),
        let output = request.renderContext.newPixelBuffer()
      else {
        request.finish(with: PigeonError(code: "decode", message: "no frame", details: nil))
        return
      }
      do {
        try step.look.draw(input, to: output, at: request.compositionTime)
        request.finish(withComposedVideoFrame: output)
      } catch {
        request.finish(with: error)
      }
    }
  }

  func cancelAllPendingVideoCompositionRequests() {
    lock.withLock { cancelled = true }
  }
}

extension FlutterStandardTypedData {
  /// Float64List 로 온 값.
  fileprivate var doubles: [Double] {
    data.withUnsafeBytes { raw in
      (0..<raw.count / 8).map { raw.loadUnaligned(fromByteOffset: $0 * 8, as: Double.self) }
    }
  }
}
