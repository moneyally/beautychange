import 'dart:io';

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/camera/camera_page.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/home/home_banner.dart';
import 'package:beautychange/features/templates/template_shelf.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 홈 배너: 저절로·손으로 넘기기, 멈춤 규칙, 장마다 가는 곳 (오너 2026-12-25).
void main() {
  setUp(tallPhone);
  final banner = find.byKey(const ValueKey('home.banner'));

  /// 지금 보이는 장.
  HomeSlide shown(WidgetTester tester) => HomeSlide.values.singleWhere(
    (b) => find.byKey(ValueKey('home.banner.${b.name}')).evaluate().isNotEmpty,
  );

  Future<void> hold(WidgetTester tester, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.pump(BcMotion.bannerHold);
      await tester.pumpAndSettle();
    }
  }

  test('장마다 사진 파일이 있고, 문구·버튼 도구는 실제로 있는 것이다', () {
    for (final b in HomeSlide.values) {
      expect(File(b.asset).existsSync(), isTrue, reason: b.asset);
    }
    expect(builtInFilterCategories.map((c) => c.id), contains('film'));
    for (final c in [ToolCategory.makeup, ToolCategory.beauty]) {
      expect(ToolRegistry.builtIn.byCategory(c).any(liveSupportsTool), isTrue, reason: c.name);
    }
  });

  testWidgets('시간이 지나면 저절로 다음 장, 끝 다음은 다시 처음', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    final seen = [shown(tester)];
    for (var i = 0; i < HomeSlide.values.length; i++) {
      await hold(tester);
      seen.add(shown(tester));
    }
    expect(seen, [...HomeSlide.values, HomeSlide.values.first]);
  });

  testWidgets('손으로 넘기면 넘어가고, 그 뒤로는 저절로 안 넘어간다. 왼쪽으로도 넘어간다', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    await tester.fling(banner, const Offset(300, 0), 1200);
    await tester.pumpAndSettle();
    expect(shown(tester), HomeSlide.values.last, reason: '처음에서 뒤로 = 마지막 장');
    await hold(tester, 3);
    expect(shown(tester), HomeSlide.values.last);
  });

  testWidgets('다른 탭에 있는 동안은 멈추고, 돌아오면 다시 넘어간다', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    await tester.fling(banner, const Offset(-300, 0), 1200);
    await tester.pumpAndSettle();
    final at = shown(tester);
    await tester.tap(find.byKey(ValueKey('tab.${en.tabMy}')));
    await tester.pumpAndSettle();
    await hold(tester, 2);
    await tester.tap(find.byKey(ValueKey('tab.${en.tabHome}')));
    await tester.pumpAndSettle();
    expect(shown(tester), at, reason: '안 보일 때 넘어가지 않았다');
    await hold(tester);
    expect(shown(tester), isNot(at), reason: '돌아오면 다시 저절로');
  });

  testWidgets('손을 대고 있는 동안은 안 넘어간다', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    final g = await tester.startGesture(tester.getCenter(banner));
    await hold(tester, 2);
    expect(shown(tester), HomeSlide.scene);
    await g.cancel();
    await hold(tester);
    expect(shown(tester), HomeSlide.effects);
  });

  testWidgets('앱이 뒤로 가면 멈춘다', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pump(BcMotion.bannerHold * 2);
    [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();
    expect(shown(tester), HomeSlide.scene);
    await hold(tester);
    expect(shown(tester), HomeSlide.effects);
  });

  testWidgets('스크롤해서 안 보이면 넘기지 않는다', (tester) async {
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    final list = Scrollable.of(tester.element(find.byType(HomeBanner))).position;
    final top = list.pixels;
    // 배너가 화면 위로 막 벗어나되 목록이 버리지 않을 만큼만.
    final box = tester.getRect(find.byType(HomeBanner));
    list.jumpTo(top + box.center.dy + 10);
    await tester.pump();
    await hold(tester, 2);
    list.jumpTo(top);
    await tester.pumpAndSettle();
    expect(shown(tester), HomeSlide.scene);
  });

  for (final (name, features) in [
    ('움직임 줄이기', const FakeAccessibilityFeatures(disableAnimations: true)),
    ('화면 읽어 주기', const FakeAccessibilityFeatures(accessibleNavigation: true)),
  ]) {
    testWidgets('$name 를 켠 기기에서는 저절로 안 넘어간다', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue = features;
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await TestApp(aiApi: FakeAiApi()).pump(tester);
      await hold(tester, 3);
      expect(shown(tester), HomeSlide.scene);
    });
  }

  testWidgets('점은 몇 번째인지 읽어 준다', (tester) async {
    final handle = tester.ensureSemantics();
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    final total = HomeSlide.values.length;
    expect(find.bySemanticsLabel(en.homeBannerPosition(1, total)), findsOneWidget);
    await hold(tester);
    expect(find.bySemanticsLabel(en.homeBannerPosition(2, total)), findsOneWidget);
    handle.dispose();
  });

  testWidgets('AI 서버가 없으면 AI 장만 빠지고 나머지는 돈다', (tester) async {
    await TestApp().pump(tester);
    expect(shown(tester), HomeSlide.effects);
    await hold(tester, 4);
    expect(shown(tester), HomeSlide.effects);
  });

  testWidgets('모든 장이 같은 높이고, 글자를 두 배로 키워도 안 넘친다', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await TestApp(aiApi: FakeAiApi()).pump(tester);
    await tester.scrollUntilVisible(
      find.byType(HomeBanner),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final h = tester.getSize(find.byType(HomeBanner)).height;
    for (var i = 0; i < HomeSlide.values.length; i++) {
      expect(tester.takeException(), isNull, reason: shown(tester).name);
      expect(tester.getSize(find.byType(HomeBanner)).height, h);
      final before = shown(tester);
      await tester.fling(banner, const Offset(-300, 0), 1200);
      await tester.pumpAndSettle();
      expect(shown(tester), isNot(before));
    }
  });

  group('누르면 그 기능으로', () {
    Future<TestApp> open(WidgetTester tester, HomeSlide slide) async {
      final app = TestApp(aiApi: FakeAiApi(), extraPrefs: {galleryPromptedKey: true})
        ..systemPickResult = '/fake/a.jpg';
      await app.pump(tester);
      await hold(tester, slide.index);
      expect(shown(tester), slide);
      await tester.tap(find.byKey(ValueKey('home.banner.${slide.name}')));
      await tester.pumpAndSettle();
      expect(app.analytics.named('home_banner_tap').single['banner'], slide.event.wire);
      return app;
    }

    testWidgets('효과 → 카메라가 켜지고 얼굴 효과 판이 펼쳐진다', (tester) async {
      await open(tester, HomeSlide.effects);
      expect(find.byType(CameraPage), findsOneWidget);
      expect(find.text(en.faceEffectTray), findsOneWidget);
    });

    testWidgets('메이크업·보정 → 고른 사진이 그 묶음으로 열린다', (tester) async {
      await open(tester, HomeSlide.makeup);
      expect(tester.widget<EditorPage>(find.byType(EditorPage)).category, ToolCategory.makeup);
    });

    testWidgets('보정 → 뷰티 묶음', (tester) async {
      await open(tester, HomeSlide.beauty);
      expect(tester.widget<EditorPage>(find.byType(EditorPage)).category, ToolCategory.beauty);
    });

    testWidgets('필름 → 템플릿 탭이 필름 필터로 좁혀진 채', (tester) async {
      await open(tester, HomeSlide.film);
      final page = tester.element(find.byType(TemplatesPage));
      expect(ProviderScope.containerOf(page).read(aiTemplatesCategoryProvider), filterKey('film'));
    });
  });
}
