import Foundation
import Photos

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
}

/// performChanges 블록에서 만든 id 를 꺼내기 위한 상자. 블록은 한 번만, 끝나기 전에 실행된다.
private final class IdentifierBox: @unchecked Sendable {
  var value: String?
}
