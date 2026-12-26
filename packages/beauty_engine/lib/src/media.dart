import 'package:beauty_engine/src/engine_error.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';

/// 사진·동영상(mp4) 보관함 저장. 권한 확인(iOS photosAdd)은 호출 쪽이 먼저 한다.
abstract interface class MediaLibrary {
  /// 저장한 항목 id. [album] 은 Android 에서만 폴더 이름으로 쓴다.
  Future<String> save(String path, {required String album});
}

class PigeonMediaLibrary implements MediaLibrary {
  new([MediaHostApi? api]) : _api = api ?? MediaHostApi();

  final MediaHostApi _api;

  @override
  Future<String> save(String path, {required String album}) =>
      guardEngine(() => _api.saveToLibrary(path, album));
}

/// 큰 사진을 폰 기본 압축기로 JPEG 로 (Android Bitmap.compress · iOS ImageIO, ADR 0073).
/// Dart 로 굽는 것보다 몇 배 빨라 덜 뜨겁다. 실패하면 [EngineException] — 호출 쪽이 Dart 로 다시 굽는다.
abstract interface class JpegEncoder {
  /// [rawPath] 는 premultiplied RGBA 원시 파일 (한 줄 = [width] × 4 바이트).
  Future<void> encode(
    String rawPath, {
    required int width,
    required int height,
    required int quality,
    required String outPath,
  });
}

class PigeonJpegEncoder implements JpegEncoder {
  new([MediaHostApi? api]) : _api = api ?? MediaHostApi();

  final MediaHostApi _api;

  @override
  Future<void> encode(
    String rawPath, {
    required int width,
    required int height,
    required int quality,
    required String outPath,
  }) => guardEngine(() => _api.encodeJpeg(rawPath, width, height, quality, outPath));
}
