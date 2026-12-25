import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/projects/project_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 내 사진에서 오려 낸 스티커의 이름: `my-<만든 때>-<가로>x<세로>`.
/// 크기가 이름에 있어 그림을 풀기 전에도 사진 위 칸을 정할 수 있다.
abstract final class MySticker {
  static final _shape = RegExp(r'^my-\d{1,20}-(\d{1,4})x(\d{1,4})$');

  static String name(DateTime at, int width, int height) =>
      'my-${at.microsecondsSinceEpoch}-${width}x$height';

  static bool isMine(String? id) => sizeOf(id) != null;

  static Size? sizeOf(String? id) {
    final m = id == null ? null : _shape.firstMatch(id);
    if (m == null) return null;
    final (w, h) = (int.parse(m[1]!), int.parse(m[2]!));
    return w < 1 || h < 1 ? null : Size(w.toDouble(), h.toDouble());
  }
}

/// 내 스티커 그림(투명 PNG)은 앱 폴더에만, 목록은 설정에. 서버로 가지 않는다 (ADR 0055).
class MyStickers {
  const new(this._ref);

  final Ref _ref;

  Future<File> file(String id) async =>
      File('${(await (await _ref.read(appDirsProvider.future)).stickers).path}/$id.png');

  /// 새 스티커를 목록 맨 앞에.
  Future<String> add(Uint8List png, int width, int height) async {
    final id = MySticker.name(DateTime.now(), width, height);
    await (await file(id)).writeAsBytes(png, flush: true);
    _ref.read(appSettingsProvider.notifier).addSticker(id);
    return id;
  }

  /// 목록에서 뺀다. 이미 붙인 작업이 있으면 그림 파일은 남긴다 ([sweep]).
  void remove(String id) => _ref.read(appSettingsProvider.notifier).removeSticker(id);

  /// 목록에도 작업(휴지통 포함)에도 없는 그림 지우기. 편집 중인 것을 건드리지 않게 앱을 켤 때만 부른다 (main).
  Future<void> sweep() async {
    final dir = await (await _ref.read(appDirsProvider.future)).stickers;
    final keep = _ref.read(appSettingsProvider).myStickers.toSet();
    final repo = _ref.read(projectRepositoryProvider);
    await for (final f in dir.list()) {
      if (f is! File) continue;
      final id = f.uri.pathSegments.last.replaceFirst(RegExp(r'\.png$'), '');
      if (keep.contains(id)) continue;
      if (MySticker.isMine(id) && await repo.usesSticker(id)) continue;
      try {
        await f.delete();
      } on FileSystemException {
        continue; // 이미 없다.
      }
    }
  }
}

final myStickersProvider = Provider<MyStickers>(MyStickers.new);

/// 앱을 켤 때 한 번 치우기 (못 치워도 그만 — 다음에 켤 때 다시).
final stickerSweepProvider = FutureProvider<void>((ref) async {
  try {
    await ref.read(myStickersProvider).sweep();
  } on Object {
    return;
  }
});
