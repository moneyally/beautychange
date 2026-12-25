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
