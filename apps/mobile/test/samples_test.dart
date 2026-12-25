import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:beautychange/core/storage/app_dirs.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/samples/sample.dart';
import 'package:beautychange/features/samples/sample_store.dart';
import 'package:beautychange/features/samples/samples.g.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:crypto/crypto.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/fake_ai_api.dart';

Uint8List _bytes(int n) => Uint8List.fromList(List.filled(64, n));
String _sha(Uint8List b) => sha256.convert(b).toString();

Sample _served(String id, Uint8List b, {List<String> tags = const ['film']}) =>
    Sample(id: id, sha256: _sha(b), tags: tags);

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('bc_samples'));
  tearDown(() => tmp.deleteSync(recursive: true));

  group('어느 필터에 어느 사진', () {
    test('모든 필터에 견본이 있고, 한 화면(8장)에 같은 얼굴·같은 사진이 두 번 안 나온다', () {
      final plan = assignSamples(builtInFilters, bundled: bundledSamples);
      expect(plan.keys, containsAll(builtInFilters.map((f) => f.id)));
      final faces = [for (final f in builtInFilters) plan[f.id]!.face];
      for (var i = 0; i < faces.length; i++) {
        final near = faces.sublist(i, (i + 8).clamp(0, faces.length));
        expect(near.toSet().length, near.length, reason: '${builtInFilters[i].id} 부터 8장: $near');
      }
      // 분류 하나만 골라 봐도 마찬가지.
      for (final c in builtInFilterCategories) {
        final inCat = [
          for (final f in builtInFilters)
            if (f.category == c.id) plan[f.id]!.face,
        ];
        for (var i = 0; i < inCat.length; i++) {
          final near = inCat.sublist(i, (i + 6).clamp(0, inCat.length));
          expect(near.toSet().length, near.length, reason: '${c.id} $i: $near');
        }
      }
    });

    test('꼭 맞춘 사진이 먼저, 서버 것이 앱 안 것보다 먼저, 같은 사람은 다른 사진이어도 떨어뜨린다', () {
      const filters = [
        FilterDef(
          id: 'a',
          version: '1.0',
          category: 'film',
          label: 'x',
          tier: ToolTier.free,
          rearIntensity: 80,
          skinProtect: 0,
        ),
        FilterDef(
          id: 'b',
          version: '1.0',
          category: 'film',
          label: 'x',
          tier: ToolTier.free,
          rearIntensity: 80,
          skinProtect: 0,
        ),
        FilterDef(
          id: 'c',
          version: '1.0',
          category: 'food',
          label: 'x',
          tier: ToolTier.free,
          rearIntensity: 80,
          skinProtect: 0,
        ),
      ];
      const bundled = [
        Sample(id: 'p1', tags: ['film'], person: 'yuna'),
        Sample(id: 'p2', tags: ['film'], person: 'yuna'),
        Sample(id: 'q', tags: ['film']),
        Sample(id: 'c_own', filters: ['c']),
      ];
      expect(assignSamples(filters, bundled: bundled).map((k, v) => MapEntry(k, v.id)), {
        'a': 'p1',
        'b': 'q',
        'c': 'c_own',
      });
      final server = [_served('s1', _bytes(1)), _served('s2', _bytes(2))];
      expect(
        assignSamples(filters, bundled: bundled, server: server).map((k, v) => MapEntry(k, v.id)),
        {'a': 's1', 'b': 's2', 'c': 'c_own'},
      );
    });

    test('서버가 준 이상한 줄은 버린다', () {
      final ok = {
        'id': 'a',
        'sha256': 'a' * 64,
        'tags': ['film', 3],
        'filters': null,
        'person': null,
      };
      expect(Sample.fromJson(ok)!.tags, ['film']);
      expect(Sample.fromJson({...ok, 'sha256': '../../x'}), isNull);
      expect(Sample.fromJson({...ok, 'id': 3}), isNull);
      expect(Sample.fromJson('x'), isNull);
    });
  });

  group('폰에 두기', () {
    test('없는 사진만 받고, 다음에 켤 때 옛 사진을 치운다', () async {
      final store = SampleStore(Directory('${tmp.path}/samples'));
      expect(await store.load(), isEmpty);
      final fetched = <String>[];
      final files = {
        for (final n in [1, 2, 3]) _sha(_bytes(n)): _bytes(n),
      };
      Future<Uint8List> fetch(String sha) async {
        fetched.add(sha);
        return files[sha]!;
      }

      final (a, b, c) = (_served('a', _bytes(1)), _served('b', _bytes(2)), _served('c', _bytes(3)));
      await store.update([a, b], fetch);
      expect((await store.load()).map((s) => s.id), ['a', 'b']);
      await store.update([b, c], fetch);
      expect(fetched, [a.sha256, b.sha256, c.sha256], reason: 'b 는 다시 받지 않는다');
      expect(store.file(a).existsSync(), isTrue, reason: '지금 화면이 쓰는 중일 수 있다');
      expect((await store.load()).map((s) => s.id), ['b', 'c']);
      expect(store.file(a).existsSync(), isFalse);
    });

    test('중간에 끊기거나 내용이 다르면 옛 목록 그대로', () async {
      final store = SampleStore(Directory('${tmp.path}/samples'));
      final a = _served('a', _bytes(1));
      await store.update([a], (_) async => _bytes(1));
      final (b, c) = (_served('b', _bytes(2)), _served('c', _bytes(3)));
      await expectLater(
        store.update([b, c], (sha) async {
          return sha == b.sha256 ? _bytes(2) : throw const AiApiException('network');
        }),
        throwsException,
      );
      await expectLater(store.update([c], (_) async => _bytes(9)), throwsFormatException);
      expect(store.file(c).existsSync(), isFalse);
      expect((await store.load()).map((s) => s.id), ['a']);
    });

    test('깨진 목록은 없는 셈 친다', () async {
      final store = SampleStore(Directory('${tmp.path}/samples')..createSync());
      File('${store.dir.path}/list.json').writeAsStringSync('{"x"');
      expect(await store.load(), isEmpty);
    });
  });

  test('서버 견본은 다음에 켤 때부터 필터 카드에 쓰인다', () async {
    final img = File('assets/samples/food_night.webp').readAsBytesSync();
    final sample = Sample(id: 'new_one', sha256: _sha(img), filters: const ['portrait_cream']);
    final api = FakeAiApi()
      ..serverSamples = [sample]
      ..sampleFiles[_sha(img)] = img;
    final store = SampleStore(Directory('${tmp.path}/samples'));
    FilterThumbs thumbs() => FilterThumbs(luts: LutCache(), store: () async => store);
    final cream = builtInFilters.firstWhere((f) => f.id == 'portrait_cream');

    TestWidgetsFlutterBinding.ensureInitialized();
    final now = thumbs();
    final before = await now.sample(cream);
    await store.update(await api.samples(), api.sampleImage);
    expect(identical(await now.sample(cream), before), isTrue, reason: '보는 중엔 안 바뀐다');

    Future<List<int>> px(FilterThumbs t) async =>
        (await (await t.sample(cream)).toByteData())!.buffer.asUint8List();
    final own = builtInFilters.firstWhere((f) => f.id == 'food_night');
    final want = (await (await now.sample(own)).toByteData())!.buffer.asUint8List();
    expect(await px(thumbs()), want);
    expect(await px(now), isNot(want));
  });

  for (final reachable in [true, false]) {
    test('앱을 켜면 서버 견본을 받아 둔다 (${reachable ? '닿을 때' : '못 닿으면 조용히'})', () async {
      final img = _bytes(7);
      final api = FakeAiApi();
      if (reachable) {
        api
          ..serverSamples = [_served('a', img)]
          ..sampleFiles[_sha(img)] = img;
      }
      final c = ProviderContainer(
        overrides: [
          aiApiProvider.overrideWithValue(api),
          appDirsProvider.overrideWith((ref) async => AppDirs(tmp)),
        ],
      );
      addTearDown(c.dispose);
      await c.read(sampleSyncProvider.future);
      final got = await (await c.read(sampleStoreProvider.future)).load();
      expect(got.map((s) => s.id), reachable ? ['a'] : isEmpty);
    });
  }

  test('목록은 그대로 저장했다 읽힌다', () {
    final s = Sample(
      id: 'a',
      sha256: 'b' * 64,
      tags: const ['film'],
      filters: const ['x'],
      person: 'p',
    );
    expect(Sample.fromJson(jsonDecode(jsonEncode(s)))!.toJson(), s.toJson());
  });
}
