import CoreGraphics
import Foundation
import ImageIO
import Photos
import UniformTypeIdentifiers

/// 사진·동영상 보관함 저장 (확장자로 가른다). 추가 전용 권한(photosAdd)만 쓰므로 앨범은 만들지 않고 카메라 롤에 넣는다.
/// 권한 확인과 사전 안내는 앱이 먼저 한다 (ensurePermission).
final class MediaHost: MediaHostApi {
  func saveToLibrary(path: String, album: String) async throws -> String {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
      throw PigeonError(code: "decode", message: "file not found", details: nil)
    }
    let box = IdentifierBox()
    let isVideo = ["mp4", "mov"].contains(url.pathExtension.lowercased())
    do {
      try await PHPhotoLibrary.shared().performChanges {
        let request = PHAssetCreationRequest.forAsset()
        request.addResource(with: isVideo ? .video : .photo, fileURL: url, options: nil)
        box.value = request.placeholderForCreatedAsset?.localIdentifier
      }
    } catch {
      throw PigeonError(code: "unknown", message: error.localizedDescription, details: nil)
    }
    return box.value ?? ""
  }

  /// RGBA 원시 파일 → JPEG (ImageIO, ADR 0073). 생성 코드가 메인 줄에서 부르므로 무거운 일은 뒤 줄로 넘긴다.
  /// Flutter 의 원시 픽셀은 premultiplied RGBA 라 premultipliedLast + byteOrder32Big 으로 읽는다.
  func encodeJpeg(rawPath: String, width: Int64, height: Int64, quality: Int64, outPath: String) async throws {
    try await Task.detached(priority: .userInitiated) {
      try MediaHost.writeJpeg(rawPath: rawPath, width: width, height: height, quality: quality, outPath: outPath)
    }.value
  }

  private static func writeJpeg(rawPath: String, width: Int64, height: Int64, quality: Int64, outPath: String) throws {
    guard (1...16384).contains(width), (1...16384).contains(height) else {
      throw PigeonError(code: "decode", message: "bad size", details: nil)
    }
    let w = Int(width)
    let h = Int(height)
    let data: Data
    do {
      // 메모리에 비춰 읽는다 (96MB 를 통째로 복사하지 않게).
      data = try Data(contentsOf: URL(fileURLWithPath: rawPath), options: .alwaysMapped)
    } catch {
      throw PigeonError(code: "decode", message: error.localizedDescription, details: nil)
    }
    guard data.count >= w * h * 4 else {
      throw PigeonError(code: "decode", message: "raw too short", details: nil)
    }
    let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
    guard let provider = CGDataProvider(data: data as CFData),
          let space = CGColorSpace(name: CGColorSpace.sRGB),
          let image = CGImage(
            width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4,
            space: space, bitmapInfo: info, provider: provider, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)
    else {
      throw PigeonError(code: "unknown", message: "image", details: nil)
    }
    let url = URL(fileURLWithPath: outPath)
    guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
      throw PigeonError(code: "unknown", message: "destination", details: nil)
    }
    let q = Double(min(max(quality, 1), 100)) / 100
    CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: q] as CFDictionary)
    guard CGImageDestinationFinalize(dest) else {
      try? FileManager.default.removeItem(at: url)
      throw PigeonError(code: "unknown", message: "finalize", details: nil)
    }
  }
}

/// performChanges 블록에서 만든 id 를 꺼내기 위한 상자. 블록은 한 번만, 끝나기 전에 실행된다.
private final class IdentifierBox: @unchecked Sendable {
  var value: String?
}
