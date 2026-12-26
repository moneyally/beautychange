import CryptoKit
import Foundation
import Photos
import UIKit

/// 사진 보관함 읽기 (카메라 왼쪽 아래 최근 사진·사진 격자).
///
/// 권한(.readWrite 전체 또는 '선택한 사진만')은 앱이 먼저 확인한다. '선택한 사진만'이면
/// PhotoKit 이 허용된 사진만 돌려준다. 썸네일·원본은 캐시 폴더 파일 경로로 준다.
final class GalleryHost: GalleryHostApi {
  private let manager = PHCachingImageManager()

  func recent(offset: Int64, limit: Int64) async throws -> [PhotoAssetMsg] {
    let options = PHFetchOptions()
    options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
    options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.image.rawValue)
    let result = PHAsset.fetchAssets(with: options)
    let start = max(0, Int(offset))
    let end = min(result.count, start + max(1, min(200, Int(limit))))
    guard start < end else { return [] }
    var out: [PhotoAssetMsg] = []
    out.reserveCapacity(end - start)
    for i in start..<end {
      let a = result.object(at: i)
      let date = a.creationDate ?? a.modificationDate ?? Date()
      out.append(PhotoAssetMsg(
        id: a.localIdentifier,
        width: Int64(a.pixelWidth),
        height: Int64(a.pixelHeight),
        takenAtMs: Int64(date.timeIntervalSince1970 * 1000)
      ))
    }
    return out
  }

  func thumbnail(id: String, size: Int64) async throws -> String {
    let px = max(32, min(1024, Int(size)))
    let asset = try Self.asset(id)
    // 사진 앱에서 고치면 id 는 그대로고 고친 시각만 바뀐다.
    let edited = Int64((asset.modificationDate?.timeIntervalSince1970 ?? 0) * 1000)
    let file = try Self.dir("gallery_thumbs")
      .appendingPathComponent("\(Self.hash("\(id)#\(px)#\(edited)")).jpg")
    if FileManager.default.fileExists(atPath: file.path) { return file.path }
    let options = PHImageRequestOptions()
    options.deliveryMode = .highQualityFormat
    options.resizeMode = .fast
    options.isNetworkAccessAllowed = true
    options.isSynchronous = false
    let image: UIImage = try await withCheckedThrowingContinuation { cont in
      manager.requestImage(
        for: asset,
        targetSize: CGSize(width: px, height: px),
        contentMode: .aspectFill,
        options: options
      ) { image, info in
        if let image { cont.resume(returning: image); return }
        let message = (info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "no image"
        cont.resume(throwing: PigeonError(code: "decode", message: message, details: nil))
      }
    }
    guard let data = Self.square(image, px).jpegData(compressionQuality: 0.85) else {
      throw PigeonError(code: "decode", message: "jpeg encode failed", details: nil)
    }
    try data.write(to: file, options: .atomic)
    return file.path
  }

  func exportOriginal(id: String) async throws -> String {
    let asset = try Self.asset(id)
    let dir = try Self.dir("gallery_pick")
    Self.purge(dir, olderThan: 24 * 60 * 60)
    let options = PHImageRequestOptions()
    options.isNetworkAccessAllowed = true
    options.version = .current
    options.deliveryMode = .highQualityFormat
    let (data, uti): (Data, String?) = try await withCheckedThrowingContinuation { cont in
      manager.requestImageDataAndOrientation(for: asset, options: options) { data, uti, _, info in
        if let data { cont.resume(returning: (data, uti)); return }
        let message = (info?[PHImageErrorKey] as? Error)?.localizedDescription ?? "no data"
        cont.resume(throwing: PigeonError(code: "decode", message: message, details: nil))
      }
    }
    let ext: String
    switch uti {
    case "public.heic", "public.heif": ext = "heic"
    case "public.png": ext = "png"
    default: ext = "jpg"
    }
    let file = dir.appendingPathComponent("\(Self.hash(id)).\(ext)")
    try data.write(to: file, options: .atomic)
    return file.path
  }

  private static func asset(_ id: String) throws -> PHAsset {
    guard let a = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject else {
      throw PigeonError(code: "decode", message: "asset not found", details: nil)
    }
    return a
  }

  private static func dir(_ name: String) throws -> URL {
    let base = try FileManager.default.url(
      for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    let url = base.appendingPathComponent(name, isDirectory: true)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
  }

  /// 편집기가 원본을 앱 폴더로 다시 복사하므로 하루 지난 임시 파일은 지운다.
  private static func purge(_ dir: URL, olderThan seconds: TimeInterval) {
    let fm = FileManager.default
    guard let files = try? fm.contentsOfDirectory(
      at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
    let cutoff = Date().addingTimeInterval(-seconds)
    for f in files {
      let date = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
      if let date, date < cutoff { try? fm.removeItem(at: f) }
    }
  }

  private static func square(_ image: UIImage, _ px: Int) -> UIImage {
    let size = CGSize(width: px, height: px)
    let scale = max(size.width / image.size.width, size.height / image.size.height)
    let drawn = CGSize(width: image.size.width * scale, height: image.size.height * scale)
    let origin = CGPoint(x: (size.width - drawn.width) / 2, y: (size.height - drawn.height) / 2)
    let format = UIGraphicsImageRendererFormat.default()
    format.scale = 1
    return UIGraphicsImageRenderer(size: size, format: format).image { _ in
      image.draw(in: CGRect(origin: origin, size: drawn))
    }
  }

  private static func hash(_ s: String) -> String {
    Insecure.SHA1.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
  }
}
