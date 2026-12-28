import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/app/bootstrap.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/filters/filter_store.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:crypto/crypto.dart';
import 'package:edit_core/edit_core.dart';
import 'package:edit_core/lut.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';

/// 진짜 색표 한 장 (앱 안 흑백 필터를 구운 것) — 받은 필터도 이렇게 생겼다.
final Uint8List _png = bakeBuiltInLut('bw_classic')!;
final _sha = sha256.convert(_png).toString();

Map<String, Object?> _item(String id, {bool hidden = false}) => {
  'id': id,
  'version': '1.0',
  'category': 'season',
  'name': {'ko': '첫눈', 'en': 'First Snow'},
  'intensity': {'rear': 70},
  'sha256': _sha,
  'skin_protect': 40,
  if (hidden) 'hidden': true,
};

Map<String, Object?> _manifest(int v, List<Map<String, Object?>> items) => {
  'version': v,
  'filters': items,
};

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('bc_filters'));
  tearDown(() {
    FilterShelf.reset();
    LutFiles.downloaded = null;
    tmp.deleteSync(recursive: true);
  });

  test('색표 머리를 알아본다', () {
    expect(isLutPng(_png), isTrue);
    expect(isLutPng(Uint8List.fromList(_png.take(30).toList())), isFalse);
    final flat = Uint8List.fromList(_png)..[24] = 8;
    expect(isLutPng(flat), isFalse);
  });

  test('받은 색표는 지문과 같을 때만 두고, 전부 받은 뒤에 목록을 바꾼다', () async {
    final store = FilterStore(Directory('${tmp.path}/luts'));
    await store.update(_manifest(1, [_item('season_first_snow')]), (_) async => _png);
    expect((await store.load()).map((f) => f.id), ['season_first_snow']);

    // 지문과 다른 내용이 오면 목록을 바꾸지 않는다.
    final other = _manifest(2, [
      _item('season_first_snow'),
      {..._item('season_more'), 'sha256': 'c' * 64},
    ]);
    await expectLater(store.update(other, (_) async => _png), throwsFormatException);
    expect((await store.load()).map((f) => f.id), ['season_first_snow']);
  });

  test('서버 목록에서 빠진 필터도 지우지 않고 숨긴 채로 남긴다', () async {
    final store = FilterStore(Directory('${tmp.path}/luts'));
    await store.update(_manifest(1, [_item('season_a'), _item('season_b')]), (_) async => _png);
    var fetched = 0;
    await store.update(_manifest(2, [_item('season_a')]), (_) async {
      fetched++;
      return _png;
    });
    expect(fetched, 0, reason: '이미 받은 색표는 다시 받지 않는다');
    final got = await store.load();
    expect({for (final f in got) f.id: f.hidden}, {'season_a': false, 'season_b': true});
  });

  test('켤 때 받은 필터를 끼우고, 이름과 색표를 앱 안 필터처럼 쓴다', () async {
    final dir = filterDirOf(tmp);
    await FilterStore(dir).update(_manifest(1, [_item('season_first_snow')]), (_) async => _png);
    await installDownloadedFilters(() async => tmp);

    final f = FilterShelf.byId('season_first_snow')!;
    expect(FilterShelf.shown, contains(f));
    expect(await loadLutBytes(f.lutAsset(CameraLens.rear)), _png);
    final table = await LutCache().table(f.id);
    expect(table.size, filterLutSize);
    expect(filterLabel(lookupAppLocalizations(const Locale('ko')), f.id), '첫눈');
    expect(filterLabel(lookupAppLocalizations(const Locale('en')), f.id), 'First Snow');
  });

  test('받은 목록을 못 읽어도 앱은 앱 안 필터로 켜진다', () async {
    Directory(filterDirOf(tmp).path).createSync();
    File('${filterDirOf(tmp).path}/list.json').writeAsStringSync('{깨짐');
    await installDownloadedFilters(() async => tmp);
    expect(FilterShelf.all, builtInFilters);
  });

  for (final reachable in [true, false]) {
    test('앱을 켜면 서버 필터를 받아 둔다 (${reachable ? '닿을 때' : '못 닿으면 조용히'})', () async {
      final api = FakeAiApi();
      if (reachable) {
        api
          ..serverFilters = _manifest(3, [_item('season_first_snow')])
          ..lutFiles[_sha] = _png;
      }
      final c = ProviderContainer(
        overrides: [
          aiApiProvider.overrideWithValue(api),
          appDirsProvider.overrideWith((ref) async => AppDirs(tmp)),
        ],
      );
      addTearDown(c.dispose);
      await c.read(filterSyncProvider.future);
      final got = await (await c.read(filterStoreProvider.future)).load();
      expect(got.map((f) => f.id), reachable ? ['season_first_snow'] : isEmpty);
    });
  }
}
