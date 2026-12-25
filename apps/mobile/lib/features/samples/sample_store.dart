import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/samples/sample.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 서버에서 받은 견본 사진을 폰에 두는 곳 (ADR 0043). 앱 폴더 `samples/`: 사진 `{sha256}.webp` + 목록 `list.json`.
/// 지워져도 다시 받고, 못 받으면 앱 안에 든 견본을 쓴다.
class SampleStore {
  const new(this.dir);

  final Directory dir;

  File get _list => File('${dir.path}/list.json');
  File file(Sample s) => File('${dir.path}/${s.sha256}.webp');

  /// 받아 둔 목록 중 사진 파일이 있는 것. 목록에 없는 옛 사진은 이때 치운다
  /// (받을 때 치우면 지금 화면이 쓰고 있는 사진이 사라질 수 있다).
  Future<List<Sample>> load() async {
    try {
      final items = jsonDecode(await _list.readAsString());
      if (items is! List<Object?>) return const [];
      final out = [
        for (final j in items)
          if (Sample.fromJson(j) case final s? when file(s).existsSync()) s,
      ];
      final keep = {for (final s in out) file(s).path, _list.path};
      await for (final f in dir.list()) {
        if (f is File && !keep.contains(f.path)) await f.delete();
      }
      return out;
    } on FileSystemException {
      return const []; // 아직 받은 적 없음.
    } on FormatException {
      return const [];
    }
  }

  /// 서버 목록에 맞춘다. 없는 사진만 한 장씩 받고, **전부 받은 뒤에** 목록을 바꾼다 —
  /// 중간에 끊기면 옛 목록 그대로, 다음에 이어서 받는다. 내용이 이름(해시)과 다르면 버린다.
  Future<void> update(List<Sample> items, Future<Uint8List> Function(String sha256) fetch) async {
    await dir.create(recursive: true);
    for (final s in items) {
      final f = file(s);
      if (f.existsSync()) continue;
      final bytes = await fetch(s.sha256!);
      if (sha256.convert(bytes).toString() != s.sha256) {
        throw const FormatException('견본 사진 내용이 목록과 달라요');
      }
      final tmp = File('${f.path}.part');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(f.path);
    }
    final tmp = File('${_list.path}.part');
    await tmp.writeAsString(jsonEncode(items), flush: true);
    await tmp.rename(_list.path);
  }
}

final sampleStoreProvider = FutureProvider<SampleStore>(
  (ref) async =>
      SampleStore(Directory('${(await ref.watch(appDirsProvider.future)).root.path}/samples')),
);

/// 앱을 켜면 한 번 서버 견본에 맞춘다. 화면엔 다음 실행부터 — 보고 있던 카드 사진이 갑자기 바뀌지 않게.
/// 서버 주소가 없는 빌드·오프라인이면 아무것도 안 한다.
final sampleSyncProvider = FutureProvider<void>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) return;
  final store = await ref.read(sampleStoreProvider.future);
  try {
    final items = await api.samples();
    // 빈 목록 = 아직 올린 것이 없는 서버. 받아 둔 것을 지우지 않는다.
    if (items.isNotEmpty) await store.update(items, api.sampleImage);
  } on Exception {
    // 네트워크·서버·저장 오류: 다음 실행 때 이어서 받는다.
  }
});
