import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/src/gen/engine_api.g.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _Host extends GalleryHostApi {
  int? offset;
  int? limit;
  bool fail = false;

  @override
  Future<List<PhotoAssetMsg>> recent(int offset, int limit) async {
    if (fail) throw PlatformException(code: 'decode');
    this.offset = offset;
    this.limit = limit;
    return [PhotoAssetMsg(id: 'a', width: 3, height: 4, takenAtMs: 1766188800000)];
  }

  @override
  Future<String> thumbnail(String id, int size) async => '/t/$id-$size.jpg';

  @override
  Future<String> exportOriginal(String id) async => '/o/$id.jpg';
}

void main() {
  test('보관함 사진을 앱 값으로 옮기고 요청 범위를 그대로 넘긴다', () async {
    final host = _Host();
    final g = PigeonPhotoGallery(host);
    final items = await g.recent(offset: 60, limit: 60);
    expect((host.offset, host.limit), (60, 60));
    expect(items.single.id, 'a');
    expect(items.single.takenAt, DateTime.utc(2025, 12, 20));
    expect(await g.thumbnail('a', size: 128), '/t/a-128.jpg');
    expect(await g.exportOriginal('a'), '/o/a.jpg');
  });

  test('네이티브 오류는 엔진 오류 코드로 바꾼다', () async {
    final g = PigeonPhotoGallery(_Host()..fail = true);
    expect(
      () => g.recent(limit: 1),
      throwsA(isA<EngineException>().having((e) => e.code, 'code', EngineErrorCode.decode)),
    );
  });
}
