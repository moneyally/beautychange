import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 만든 사진을 보관함에 넣기 (편집기·여러 장 보정 공통).
class LibrarySaver {
  new({required this.media, required this.dirs});

  final MediaLibrary media;
  final Future<AppDirs> Function() dirs;

  bool _skipped = false;

  /// 지난번에 물은 뒤로 위치를 지울 수 없어 넣지 않은 원본이 있나 (한 번 알려 주면 지워진다).
  bool takeSkippedOriginal() {
    final was = _skipped;
    _skipped = false;
    return was;
  }

  /// [path] 를 넣는다. [original] 을 주면 원본도 같이 — '위치 정보 남기기'가 꺼져 있으면 위치만 지운 복사본으로
  /// (원본 파일은 그대로). 위치를 지울 수 없는 원본은 넣지 않는다 ([takeSkippedOriginal]). 보관함이 거절하면 false.
  Future<bool> save(
    String path, {
    required String album,
    required bool keepLocation,
    String? original,
  }) async {
    try {
      await media.save(path, album: album);
      if (original != null) {
        try {
          await _saveOriginal(original, album: album, keepLocation: keepLocation);
        } on FileSystemException {
          // 원본 파일을 못 읽었다 → 원본은 넣지 않는다 (보정한 사진은 이미 들어갔다). 위치가 남은 채로 넣지 않게.
        } on EngineException {
          // 원본만 거절당했다. 실패로 돌려주면 다시 저장해서 보정한 사진이 두 장이 된다.
        }
      }
      return true;
    } on EngineException {
      return false;
    }
  }

  Future<void> _saveOriginal(
    String source, {
    required String album,
    required bool keepLocation,
  }) async {
    final d = await dirs();
    final copy = await d.originalForLibrary(source, keepLocation: keepLocation);
    if (copy == null) {
      _skipped = true;
      return;
    }
    try {
      await media.save(copy.path, album: album);
    } finally {
      if (copy.temp) await d.discard(copy.path);
    }
  }
}

final librarySaverProvider = Provider<LibrarySaver>(
  (ref) => LibrarySaver(
    media: ref.watch(mediaLibraryProvider),
    dirs: () => ref.read(appDirsProvider.future),
  ),
);
