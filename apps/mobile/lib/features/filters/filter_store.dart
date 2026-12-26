import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:crypto/crypto.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 서버에서 받은 필터를 폰에 두는 곳 (ADR 0071). 앱 폴더 `luts/`: 색표 `{sha256}.png` + 목록 `list.json`.
///
/// 받은 필터는 지우지 않는다: 그 필터로 만든 작업이 계속 같은 색으로 그려져야 해서다.
/// 서버 목록에서 빠지면 숨긴 필터로 남긴다 (새로 고르지만 못한다). 색표는 백업에서 빠지는 앱 폴더에 있다 (ADR 0069).
class FilterStore {
  const new(this.dir);

  final Directory dir;

  File get _list => File('${dir.path}/list.json');
  File lut(String sha256) => File('${dir.path}/$sha256.png');

  /// 받아 둔 필터 중 색표 파일이 다 있는 것. 못 읽으면 빈 목록 (앱 안 필터만 보인다).
  Future<List<FilterDef>> load() async {
    try {
      final drop = parseFilterDrop(jsonDecode(await _list.readAsString()));
      return [
        for (final f in drop.filters)
          if (_lutsOf(f).every((sha) => lut(sha).existsSync())) f,
      ];
    } on FileSystemException {
      return const []; // 아직 받은 적 없음.
    } on FormatException {
      return const [];
    }
  }

  static List<String> _lutsOf(FilterDef f) => [?f.sha256, ?f.frontSha256];

  /// 서버 목록에 맞춘다. 없는 색표만 받고 **전부 받은 뒤에** 목록을 바꾼다 —
  /// 중간에 끊기면 옛 목록 그대로, 다음에 이어서 받는다. 내용이 이름(해시)과 다르거나 색표 모양이 아니면 버린다.
  Future<void> update(Object? manifest, Future<Uint8List> Function(String sha256) fetch) async {
    final drop = parseFilterDrop(manifest);
    await dir.create(recursive: true);
    for (final f in drop.filters) {
      for (final sha in _lutsOf(f)) {
        final file = lut(sha);
        if (file.existsSync()) continue;
        final bytes = await fetch(sha);
        if (sha256.convert(bytes).toString() != sha || !isLutPng(bytes)) {
          throw const FormatException('받은 색표가 목록과 달라요');
        }
        final tmp = File('${file.path}.part');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
      }
    }
    final items = [
      for (final j in (manifest! as Map<String, Object?>)['filters']! as List<Object?>)
        if (j is Map<String, Object?> && drop.filters.any((f) => f.id == j['id'])) j,
    ];
    // 예전에 받았는데 이번 목록에 없는 필터는 숨겨서 남긴다.
    final ids = {for (final j in items) j['id']};
    for (final old in await _oldItems()) {
      if (!ids.contains(old['id'])) items.add({...old, 'hidden': true});
    }
    final tmp = File('${_list.path}.part');
    await tmp.writeAsString(jsonEncode({'version': drop.version, 'filters': items}), flush: true);
    await tmp.rename(_list.path);
  }

  Future<List<Map<String, Object?>>> _oldItems() async {
    try {
      final j = jsonDecode(await _list.readAsString());
      if (j case {'filters': final List<Object?> list}) {
        return [...list.whereType<Map<String, Object?>>()];
      }
    } on FileSystemException {
      // 처음 받는다.
    } on FormatException {
      // 깨진 목록은 버리고 새로 쓴다.
    }
    return const [];
  }
}

/// 33³ 색표 PNG 머리 (1089×33, 16비트 RGB). 서버와 같은 검사.
bool isLutPng(List<int> b) {
  const sig = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length < 33) return false;
  for (var i = 0; i < 8; i++) {
    if (b[i] != sig[i]) return false;
  }
  int u32(int i) => b[i] << 24 | b[i + 1] << 16 | b[i + 2] << 8 | b[i + 3];
  const side = filterLutSize;
  return u32(16) == side * side && u32(20) == side && b[24] == 16 && b[25] == 2;
}

/// 받은 필터 폴더 (`<앱 폴더>/luts`).
Directory filterDirOf(Directory root) => Directory('${root.path}/luts');

final filterStoreProvider = FutureProvider<FilterStore>(
  (ref) async => FilterStore(filterDirOf((await ref.watch(appDirsProvider.future)).root)),
);

/// 앱을 켜면 한 번 서버 필터 목록에 맞춘다. 새 필터는 다음 실행부터 — 쓰는 중에 띠가 바뀌지 않게.
/// 서버 주소가 없는 빌드·오프라인이면 아무것도 안 한다.
final filterSyncProvider = FutureProvider<void>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) return;
  final store = await ref.read(filterStoreProvider.future);
  try {
    final manifest = await api.filters();
    // 판 0 = 아직 낸 필터가 없는 서버. 받아 둔 것을 건드리지 않는다.
    if (manifest case {'version': final int v} when v > 0) {
      await store.update(manifest, api.filterLut);
    }
  } on Exception {
    // 네트워크·서버·저장 오류: 다음 실행 때 이어서 받는다.
  }
});
