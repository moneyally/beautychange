import 'dart:io';

import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

/// 지워도 되는 임시 파일 (나 → 임시 파일 지우기).
///
/// 지우는 곳: 기기 임시 폴더(사진 고르기·촬영 중 만든 사본, 얼굴 찾기용 그림)와
/// 내보낸 결과 사본(사진 보관함에 이미 들어간 것).
/// 지우지 않는 곳: 프로젝트 원본 사본(sources), AI 보관함(ai_results), 설정.
class TempFiles {
  const new(this._folders);

  final Future<List<Directory>> Function() _folders;

  /// 폴더 위치를 못 얻으면(플러그인 없음 등) 지울 것이 없는 것으로 본다.
  Future<List<Directory>> _safeFolders() async {
    try {
      return await _folders();
    } on Exception {
      return const [];
    }
  }

  /// 지울 수 있는 파일 크기 합 (바이트). 읽다 사라진 파일은 건너뛴다.
  Future<int> size() async {
    var total = 0;
    for (final dir in await _safeFolders()) {
      if (!dir.existsSync()) continue;
      try {
        await for (final e in dir.list(recursive: true, followLinks: false)) {
          if (e is File) {
            try {
              total += await e.length();
            } on FileSystemException {
              // 세는 사이에 다른 곳에서 지운 파일.
            }
          }
        }
      } on FileSystemException {
        // 폴더째 사라짐 (OS 가 비움).
      }
    }
    return total;
  }

  /// 폴더 안을 비운다 (폴더 자체는 둔다). 지우지 못한 것(쓰는 중)은 건너뛴다.
  Future<void> clear() async {
    for (final dir in await _safeFolders()) {
      if (!dir.existsSync()) continue;
      try {
        await for (final e in dir.list(followLinks: false)) {
          try {
            await e.delete(recursive: true);
          } on FileSystemException {
            // 다른 곳에서 쓰는 중.
          }
        }
      } on FileSystemException {
        // 폴더째 사라짐.
      }
    }
  }
}

final tempFilesProvider = Provider<TempFiles>(
  (ref) => TempFiles(() async {
    final dirs = await ref.read(appDirsProvider.future);
    return [await getTemporaryDirectory(), await dirs.exports];
  }),
);

/// 나 탭에 보일 임시 파일 크기. 지운 뒤 invalidate 한다.
final FutureProvider<int> tempFilesSizeProvider = FutureProvider.autoDispose<int>(
  (ref) => ref.watch(tempFilesProvider).size(),
);
