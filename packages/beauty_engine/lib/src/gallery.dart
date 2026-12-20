import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:flutter/foundation.dart';

/// 사진 보관함의 사진 한 장 (픽셀 없음).
@immutable
class PhotoAsset {
  const new({required this.id, required this.width, required this.height, required this.takenAt});

  /// iOS localIdentifier, Android content URI. 앱은 이 값을 그대로 되돌려주기만 한다.
  final String id;
  final int width;
  final int height;
  final DateTime takenAt;

  @override
  bool operator ==(Object other) => other is PhotoAsset && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// 사진 보관함 읽기. 사진 읽기 권한(photosFull)이 쓸 수 있을 때만 부른다.
abstract interface class PhotoGallery {
  /// 최근 사진부터 [offset] 번째에서 [limit] 장.
  Future<List<PhotoAsset>> recent({required int limit, int offset = 0});

  /// [size] px 정사각 썸네일 파일 경로.
  Future<String> thumbnail(String id, {required int size});

  /// 편집용 원본 파일 경로 (앱 캐시 폴더).
  Future<String> exportOriginal(String id);
}

class PigeonPhotoGallery implements PhotoGallery {
  new([GalleryHostApi? api]) : _api = api ?? GalleryHostApi();

  final GalleryHostApi _api;

  @override
  Future<List<PhotoAsset>> recent({required int limit, int offset = 0}) => guardEngine(() async {
    final items = await _api.recent(offset, limit);
    return [
      for (final m in items)
        PhotoAsset(
          id: m.id,
          width: m.width,
          height: m.height,
          takenAt: DateTime.fromMillisecondsSinceEpoch(m.takenAtMs, isUtc: true),
        ),
    ];
  });

  @override
  Future<String> thumbnail(String id, {required int size}) =>
      guardEngine(() => _api.thumbnail(id, size));

  @override
  Future<String> exportOriginal(String id) => guardEngine(() => _api.exportOriginal(id));
}
