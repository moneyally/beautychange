import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/core/storage/library_saver.dart';
import 'package:flutter_test/flutter_test.dart';

/// [refuse] 만 거절하는 보관함.
class _Picky extends FakeMediaLibrary {
  new(this.refuse);

  final String refuse;

  @override
  Future<String> save(String path, {required String album}) async {
    if (path == refuse) throw const EngineException(EngineErrorCode.decode);
    return await super.save(path, album: album);
  }
}

void main() {
  Future<bool> save(_Picky media) => LibrarySaver(
    media: media,
    dirs: () async => AppDirs(Directory.systemTemp),
  ).save('/a/edited.jpg', album: 'x', keepLocation: true, original: '/a/original.heic');

  test('보정한 사진이 들어갔으면 원본만 거절당해도 실패라고 하지 않는다 (다시 저장하면 두 장이 된다)', () async {
    final media = _Picky('/a/original.heic');
    expect(await save(media), isTrue);
    expect(media.saved, ['/a/edited.jpg']);
  });

  test('보정한 사진이 거절당하면 실패다', () async {
    expect(await save(_Picky('/a/edited.jpg')), isFalse);
  });
}
