import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/templates/filter_thumbs.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

AppLocalizations _l(WidgetTester t) => AppLocalizations.of(t.element(find.byType(Scaffold).first));

FilterDef _filter(String id) => builtInFilters.firstWhere((f) => f.id == id);
AiTemplateDef _ai(String id) => builtInAiTemplates.firstWhere((t) => t.id == id);

void main() {
  group('보일 칸 고르기', () {
    final a = AiItem(_ai('studio_profile'));
    final b = AiItem(_ai('film_couple'));
    final f1 = FilterItem(builtInFilters.first);
    final f2 = FilterItem(builtInFilters.last);
    final all = <TemplateItem>[a, b, f1, f2];
    List<TemplateItem> pick({
      TemplateScope scope = TemplateScope.all,
      String? category,
      String query = '',
      Set<String> favs = const {},
      List<String> recent = const [],
      Set<String> made = const {},
      Map<String, int> popular = const {},
    }) => pickTemplateItems(
      all: all,
      popular: popular,
      scope: scope,
      category: category,
      query: query,
      isFavorite: favs.contains,
      recent: recent,
      made: made,
      words: (i) => switch (i) {
        AiItem(:final t) => 'ai ${t.id}',
        FilterItem(:final f) => 'Filter ${f.id}',
      },
    );

    test('전체는 목록 순서, 분류·검색어(대소문자 무시)로 좁힌다', () {
      expect(pick(), all);
      expect(pick(category: aiKey('couple')), [b]);
      expect(pick(category: filterKey(f2.f.category)).contains(f2), isTrue);
      expect(pick(query: '  FILTER '), [f1, f2]);
      expect(pick(query: 'couple'), [b]);
      expect(pick(query: '없는말'), isEmpty);
    });

    test('즐겨찾기는 별 누른 것만, 최근은 쓴 순서대로, 내 작품은 만들어 본 AI 템플릿만', () {
      expect(pick(scope: TemplateScope.favorites, favs: {f2.key, a.key}), [a, f2]);
      expect(pick(scope: TemplateScope.recent, recent: [f2.key, 'f:지운필터', a.key]), [f2, a]);
      expect(pick(scope: TemplateScope.mine, made: {b.key}), [b]);
      expect(pick(scope: TemplateScope.recent, recent: [f2.key, a.key], query: 'ai'), [a]);
    });

    test('인기는 많이 만든 AI 템플릿 순서, 0 이나 필터는 빼고 검색어도 지킨다 (ADR 0029)', () {
      final popular = {'studio_profile': 3, 'film_couple': 12, 'not_listed': 99};
      expect(pick(scope: TemplateScope.popular, popular: popular), [b, a]);
      expect(pick(scope: TemplateScope.popular, popular: {'studio_profile': 0}), isEmpty);
      expect(pick(scope: TemplateScope.popular, popular: popular, query: 'studio'), [a]);
    });
  });

  group('인기 칩', () {
    testWidgets('서버가 사용 수를 주면 칩이 보이고, 누르면 많이 만든 순서', (tester) async {
      final app = TestApp(aiApi: FakeAiApi()..popular = {'film_couple': 40});
      await app.pump(tester, location: Routes.templates);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.scope.popular')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('templates.card.ai:film_couple')), findsOneWidget);
      expect(find.byKey(const ValueKey('templates.card.ai:studio_profile')), findsNothing);
    });

    testWidgets('사용 수가 없으면 칩을 숨긴다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.templates);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('templates.scope.popular')), findsNothing);
    });
  });

  test('격자 순서: 표지 있는 AI 먼저, 표지 없는 AI 는 필터 사이에 섞고 하나도 빠뜨리지 않는다', () {
    final ai = builtInAiTemplates.where((t) => t.listed).toList();
    final mixed = mixTemplateItems(ai: ai, filters: builtInFilters);
    final covered = ai.where((t) => t.cover != null).length;
    expect(covered, greaterThan(0));
    expect(mixed.take(covered).every((i) => i is AiItem && i.t.cover != null), isTrue);
    expect(mixed.length, ai.length + builtInFilters.length);
    expect(mixed.map((i) => i.key).toSet().length, mixed.length);
    // 표지 없는 카드 둘이 바로 붙어 있지 않다 (필터가 충분할 때).
    for (var i = 1; i < mixed.length; i++) {
      final a = mixed[i - 1];
      final b = mixed[i];
      expect(
        a is AiItem && a.t.cover == null && b is AiItem && b.t.cover == null,
        isFalse,
        reason: '$i',
      );
    }
    expect(mixTemplateItems(ai: const [], filters: builtInFilters).length, builtInFilters.length);
  });

  group('엇갈린 격자', () {
    test('가장 낮은 열에 차례대로 넣어 열 높이가 고르다', () {
      // 키 큰 카드(1.5) 하나 뒤 낮은 카드(1)들은 다른 열로 먼저 간다.
      final cols = splitIntoColumns<double>([1.5, 1, 1, 1.5, 1], 2, (r) => r);
      // 높이(카드 + 아래 줄 0.4): 왼쪽 1.9 → 오른쪽 1.4 → 오른쪽 2.8 → 왼쪽 3.8 → 오른쪽 4.2.
      expect(cols, [
        [1.5, 1.5],
        [1, 1, 1],
      ]);
      expect(splitIntoColumns<double>([], 3, (r) => r), [<double>[], <double>[], <double>[]]);
    });

    test('폰은 2열, 넓으면 칸이 최대 너비를 넘지 않게 열이 는다', () {
      expect(templateColumns(360), 2);
      expect(templateColumns(700), greaterThan(2));
      expect(templateColumns(1200), greaterThan(templateColumns(700)));
    });
  });

  group('화면', () {
    testWidgets('필터 별은 카메라 즐겨찾기와 같고, 즐겨찾기 칩에 모인다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      final l = _l(tester);
      final f = builtInFilters.first;
      await tester.tap(find.byKey(ValueKey('templates.fav.${filterKey(f.id)}')));
      await tester.pumpAndSettle();
      expect(app.container.read(appSettingsProvider).favoriteFilters, contains(f.id));
      await tester.tap(find.byKey(const ValueKey('templates.scope.favorites')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('templates.card.${filterKey(f.id)}')), findsOneWidget);
      expect(
        find.byKey(ValueKey('templates.card.${filterKey(builtInFilters[1].id)}')),
        findsNothing,
      );
      await tester.tap(find.byKey(ValueKey('templates.fav.${filterKey(f.id)}')));
      await tester.pumpAndSettle();
      expect(find.text(l.templatesEmptyFavorites), findsOneWidget);
    });

    testWidgets('AI 별은 기기에 남고 다시 열어도 그대로', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.templates);
      await tester.tap(find.byKey(const ValueKey('templates.fav.ai:studio_profile')));
      await tester.pumpAndSettle();
      expect(app.container.read(templateShelfProvider).favorites, ['ai:studio_profile']);
      expect((await TemplateMarkStore(app.db).load()).favorites, ['ai:studio_profile']);
    });

    testWidgets('필터 사용 → 그 필터로 카메라, 최근 칩 맨 앞에', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      final f = builtInFilters[1];
      final use = find.byKey(ValueKey('templates.use.${filterKey(f.id)}'));
      await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(use);
      await tester.pumpAndSettle();
      // 찍을지·내 사진에 입힐지 고른다. 고르기 전엔 최근에 안 남는다.
      expect(app.container.read(templateShelfProvider).recent, isEmpty);
      await tester.tap(find.byKey(const ValueKey('templates.how._FilterUse.camera')));
      await tester.pumpAndSettle();
      expect(app.router.state.uri.toString(), Routes.cameraWith(filterId: f.id));
      expect(app.container.read(templateShelfProvider).recent.first, filterKey(f.id));
      app.router.go(Routes.templates);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.scope.recent')));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('templates.card.${filterKey(f.id)}')), findsOneWidget);
    });

    testWidgets('필터 사용 → 내 사진에 입히기: 사진을 고르면 그 필터가 들어간 채 필터 묶음이 열린다', (tester) async {
      final app = TestApp(extraPrefs: {galleryPromptedKey: true})
        ..systemPickResult = '/fake/picked.jpg';
      await app.pump(tester, location: Routes.templates);
      final f = builtInFilters[2];
      final use = find.byKey(ValueKey('templates.use.${filterKey(f.id)}'));
      await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(use);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.how._FilterUse.photo')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.editor);
      expect(app.router.state.uri.queryParameters['filter'], f.id);
      expect(app.router.state.uri.queryParameters['tool'], ToolCategory.filter.name);
      final args = EditorArgs(
        sourcePath: '/fake/picked.jpg',
        category: ToolCategory.filter,
        filterId: f.id,
      );
      final ops = app.container.read(editorControllerProvider(args)).stack.active;
      expect(ops.map((o) => (o.type, o.params['filter'], o.params['amount'])), [
        ('filter.lut', f.id, f.rearIntensity),
      ]);
    });

    testWidgets('모르는 필터 이름이 주소로 와도 편집기는 빈 묶음으로 연다', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      const args = EditorArgs(sourcePath: '/fake/a.jpg', filterId: 'no_such_filter');
      final sub = app.container.listen(editorControllerProvider(args), (_, _) {});
      addTearDown(sub.close);
      for (var i = 0; i < 20 && sub.read().status == EditorStatus.loading; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(sub.read().status, EditorStatus.ready);
      expect(sub.read().stack.active, isEmpty);
    });

    testWidgets('편집기를 열자마자 닫아도(불러오는 중) 닫힌 곳에 쓰다 오류가 나지 않는다', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      const args = EditorArgs(sourcePath: '/fake/a.jpg');
      app.container.read(editorControllerProvider(args)); // 듣는 사람이 없어 바로 정리된다
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('내 사진에 입히기에서 사진 고르기를 취소하면 최근에 남지 않는다', (tester) async {
      final app = TestApp(extraPrefs: {galleryPromptedKey: true}); // 시스템 선택기가 아무것도 안 돌려줌
      await app.pump(tester, location: Routes.templates);
      final f = builtInFilters[2];
      final use = find.byKey(ValueKey('templates.use.${filterKey(f.id)}'));
      await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(use);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.how._FilterUse.photo')));
      await tester.pumpAndSettle();
      expect(app.systemPicks, 1);
      expect(app.router.state.matchedLocation, Routes.templates);
      expect(app.container.read(templateShelfProvider).recent, isEmpty);
    });

    testWidgets('사진 고르기를 그만두면 아무 데도 안 가고 최근에도 안 남는다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      final f = builtInFilters[2];
      final use = find.byKey(ValueKey('templates.use.${filterKey(f.id)}'));
      await tester.scrollUntilVisible(use, 200, scrollable: find.byType(Scrollable).first);
      await tester.tap(use);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10)); // 시트 밖 = 닫기
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.templates);
      expect(app.container.read(templateShelfProvider).recent, isEmpty);
    });

    testWidgets('검색: 이름으로 좁히고, 없으면 다른 말로 찾으라고 한다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      final l = _l(tester);
      final f = builtInFilters.last;
      await tester.enterText(find.byKey(const ValueKey('templates.search')), filterLabel(l, f.id));
      await tester.pumpAndSettle();
      expect(find.byKey(ValueKey('templates.card.${filterKey(f.id)}')), findsOneWidget);
      expect(
        find.byKey(ValueKey('templates.card.${filterKey(builtInFilters.first.id)}')),
        findsNothing,
      );
      await tester.enterText(find.byKey(const ValueKey('templates.search')), 'zzzz없음');
      await tester.pumpAndSettle();
      expect(find.text(l.templatesEmptySearch), findsOneWidget);
      await tester.tap(find.byTooltip(l.templatesSearchClear));
      await tester.pumpAndSettle();
      expect(find.text(l.templatesEmptySearch), findsNothing);
    });

    testWidgets('분류 시트로 필터 분류를 고르고, 칩의 X 로 푼다', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.templates);
      final bw = builtInFilters.firstWhere((f) => f.category == 'bw');
      await tester.tap(find.byKey(const ValueKey('templates.categories')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('templates.sheet.f:bw')));
      await tester.pumpAndSettle();
      expect(app.container.read(aiTemplatesCategoryProvider), 'f:bw');
      expect(find.byKey(ValueKey('templates.card.${filterKey(bw.id)}')), findsOneWidget);
      expect(
        find.byKey(ValueKey('templates.card.${filterKey(builtInFilters.first.id)}')),
        findsNothing,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('templates.category.chip')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('templates.category.chip')),
          matching: find.byIcon(Icons.close),
        ),
      );
      await tester.pumpAndSettle();
      expect(app.container.read(aiTemplatesCategoryProvider), isNull);
    });

    testWidgets('AI 가 없는 빌드엔 내 작품 칩이 없고, 있으면 만든 템플릿만 보인다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        history: [
          AiHistoryEntry(
            jobId: 'j1',
            template: 'film_couple',
            createdAt: DateTime.utc(2026),
            status: 'done',
          ),
        ],
      );
      await app.pump(tester, location: Routes.templates);
      final mine = find.byKey(const ValueKey('templates.scope.mine'));
      await tester.ensureVisible(mine);
      await tester.pumpAndSettle();
      await tester.tap(mine);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('templates.card.ai:film_couple')), findsOneWidget);
      expect(find.byKey(const ValueKey('templates.card.ai:studio_profile')), findsNothing);
    });
  });

  testWidgets('자산 묶음이 캐시를 쥔 뒤에도 LUT 표를 Isolate 에서 읽는다 (보낼 수 없는 값을 데려가지 않는다)', (tester) async {
    final f = builtInFilters.first;
    final table = await tester.runAsync(() async {
      // 그림 목록(AssetManifest)을 읽으면 자산 묶음 캐시에 SynchronousFuture 가 남는다 — 앱에선 Image.asset 이 한다.
      await AssetManifest.loadFromAssetBundle(rootBundle);
      return await LutCache().table(f.id, bundle: rootBundle);
    });
    expect(table!.size, greaterThan(1));
  });

  testWidgets('필터 미리보기는 견본 사진에 그 필터를 입힌 그림이고 원본과 색이 다르다', (tester) async {
    final thumbs = FilterThumbs(luts: LutCache());
    final f = _filter(builtInFilters.firstWhere((d) => d.id.startsWith('film')).id);
    final out = await tester.runAsync(() async {
      final sample = await thumbs.sample();
      final img = await thumbs.of(f);
      final a = (await sample.toByteData())!.buffer.asUint8List();
      final b = (await img!.toByteData())!.buffer.asUint8List();
      return (sample, img, a, b);
    });
    final (sample, img, a, b) = out!;
    expect((img.width, img.height), (sample.width, sample.height));
    var diff = 0;
    for (var i = 0; i < a.length; i += 4) {
      diff += (a[i] - b[i]).abs() + (a[i + 1] - b[i + 1]).abs() + (a[i + 2] - b[i + 2]).abs();
    }
    expect(diff / (a.length / 4), greaterThan(3), reason: '필터 색이 실제로 입혀졌다');
    expect(thumbs.cached(f.id), same(img), reason: '한 번 구운 건 기억한다');
    expect(b.length, a.length);
  });
  testWidgets('음식·풍경·밤·계절 필터는 제 사진(견본)에 입히고, 인물 필터는 기본 인물 견본', (tester) async {
    final thumbs = FilterThumbs(luts: LutCache());
    final food = _filter('food_iced');
    final portrait = builtInFilters.firstWhere((d) => d.category == 'portrait');
    final out = await tester.runAsync(() async {
      final own = await thumbs.sample(food);
      final base = await thumbs.sample(portrait);
      final img = await thumbs.of(food);
      Future<Uint8List> px(ui.Image i) async => (await i.toByteData())!.buffer.asUint8List();
      return (await px(own), await px(base), await px(img!));
    });
    final (own, base, img) = out!;
    double diff(Uint8List a, Uint8List b) {
      var d = 0;
      for (var i = 0; i < a.length; i += 4) {
        d += (a[i] - b[i]).abs() + (a[i + 1] - b[i + 1]).abs() + (a[i + 2] - b[i + 2]).abs();
      }
      return d / (a.length / 4) / 3;
    }

    expect(diff(own, base), greaterThan(20), reason: '음료 필터 견본은 인물 사진이 아니다');
    expect(diff(img, own), lessThan(diff(img, base)), reason: '카드 그림은 제 견본에 입힌 것');
  });

  test('견본 사진은 필터 id 로만 있고, 음식·풍경·밤·계절 필터는 모두 제 사진이 있다 (360 정사각)', () {
    final dir = Directory('assets/samples');
    final names = {
      for (final f in dir.listSync().whereType<File>())
        f.uri.pathSegments.last.replaceAll('.webp', ''),
    };
    final ids = {for (final f in builtInFilters) f.id};
    final people = names.where((n) => n.startsWith('people_')).toSet();
    expect(people.length, greaterThanOrEqualTo(8), reason: '얼굴 하나를 돌려쓰지 않는다');
    expect(names.difference(ids).difference(people), isEmpty, reason: '모르는 필터 이름의 사진');
    final need = {
      for (final f in builtInFilters)
        if (const {'food', 'scenery', 'night', 'season'}.contains(f.category)) f.id,
    };
    expect(need.difference(names), isEmpty, reason: '제 사진이 없는 필터');
    for (final n in names) {
      final bytes = File('assets/samples/$n.webp').readAsBytesSync();
      final im = img.decodeWebP(bytes)!;
      expect((im.width, im.height), (360, 360), reason: n);
    }
    expect(
      FilterThumbs.sampleAssetFor('food_iced', {'assets/samples/food_iced.webp'}),
      'assets/samples/food_iced.webp',
    );
    expect(FilterThumbs.sampleAssetFor('portrait_cream', const {}), FilterThumbs.sampleAsset);
    // 옆 필터끼리는 다른 사람, 같은 필터는 언제나 같은 사진.
    final assets = {for (final n in names) 'assets/samples/$n.webp'};
    for (final (a, b) in [('portrait_neutral', 'portrait_cream'), ('film_warm', 'film_cool')]) {
      final one = FilterThumbs.sampleAssetFor(a, assets);
      expect(one, isNot(FilterThumbs.sampleAssetFor(b, assets)));
      expect(one, FilterThumbs.sampleAssetFor(a, assets));
      expect(one, startsWith(FilterThumbs.peoplePrefix));
    }
  });
}
