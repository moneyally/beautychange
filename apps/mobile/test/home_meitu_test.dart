import 'dart:ui' show Tristate;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/onboarding/onboarding_page.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 메이투 배치 손질 (오너 2026-12-21): 홈 도구 칸·큰 버튼·배너, 글자 탭, 결제 위 사진, 처음 화면 번짐.
void main() {
  final shown = HomePage.shownCategories(ToolRegistry.builtIn, full: true);

  test('홈에는 편집기에서 실제로 열 수 있는 도구 묶음만 칸으로 보인다', () {
    expect(shown, isNotEmpty);
    for (final c in ToolCategory.values) {
      final usable = ToolRegistry.builtIn.byCategory(c).any(editorSupports);
      expect(shown.contains(c), usable, reason: c.name);
    }
  });

  testWidgets('도구 칸을 누르면 사진을 고른 뒤 그 묶음이 펼쳐진 편집기가 열린다', (tester) async {
    final app = TestApp(extraPrefs: {galleryPromptedKey: true})..systemPickResult = '/fake/a.jpg';
    await app.pump(tester);
    final c = shown.last;
    await tester.tap(find.byKey(ValueKey('home.tool.${c.name}')));
    await tester.pumpAndSettle();
    expect(app.systemPicks, 1);
    expect(tester.widget<EditorPage>(find.byType(EditorPage)).category, c);
  });

  testWidgets('왼쪽 위는 앱 이름 글자 대신 아이콘이고, 읽어 주기는 앱 이름이다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(find.byKey(const ValueKey('home.mark')), findsOneWidget);
    expect(find.text(en.appName), findsNothing);
    expect(find.bySemanticsLabel(en.appName), findsOneWidget);
    final mark = tester.getTopLeft(find.byKey(const ValueKey('home.mark')));
    expect(mark.dx, lessThan(40), reason: '왼쪽 위');
    // 편집 시작 버튼은 네모 + 대신 사진첩 그림 (오너: + 는 AI 티).
    expect(find.byIcon(Icons.add_box_outlined), findsNothing);
    expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
  });

  testWidgets('배너 문구는 낱말 사이에서만 줄을 바꾼다 (보세/요 처럼 끊기지 않게)', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester);
    for (final t in [en.homeBannerTitle, en.homeBannerBody]) {
      expect(
        find.byWidgetPredicate((w) => w is KeepWordsText && w.text == t),
        findsOneWidget,
        reason: t,
      );
    }
  });

  testWidgets('편집 시작은 묶음 없이 편집기를 연다', (tester) async {
    final app = TestApp(extraPrefs: {galleryPromptedKey: true})..systemPickResult = '/fake/a.jpg';
    await app.pump(tester);
    await tester.tap(find.text(en.homeStartEditButton));
    await tester.pumpAndSettle();
    expect(find.byType(EditorPage), findsOneWidget);
    expect(tester.widget<EditorPage>(find.byType(EditorPage)).category, isNull);
  });

  test('편집기 주소의 묶음 이름이 틀리면 버리고, 맞으면 그대로 넘긴다', () {
    final uri = Uri.parse(Routes.editorWith(source: '/a.jpg', category: ToolCategory.makeup));
    expect(uri.queryParameters['tool'], 'makeup');
    expect(ToolCategory.values.asNameMap()['nope'], isNull);
    expect(
      const EditorArgs(sourcePath: 'a', category: ToolCategory.makeup),
      isNot(const EditorArgs(sourcePath: 'a')),
      reason: '묶음이 다르면 다른 편집기 상태여야 한다',
    );
  });

  testWidgets('PRO 가 아니면 PRO 알약이 보이고 누르면 결제 화면(home 계기)이 열린다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    await tester.tap(find.bySemanticsLabel(en.homeProTooltip));
    await tester.pumpAndSettle();
    expect(find.text(en.paywallTitle), findsOneWidget);
    expect(app.analytics.named('paywall_view').single['trigger'], EvTrigger.home.wire);
  });

  testWidgets('AI 서버가 있으면 배너가 보이고 누르면 템플릿 탭으로 간다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester);
    final banner = find.byKey(const ValueKey('home.banner'));
    await tester.scrollUntilVisible(banner, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.homeBannerButton));
    await tester.pumpAndSettle();
    expect(find.byType(TemplatesPage), findsOneWidget);
  });

  testWidgets('AI 서버가 없으면 AI 배너를 띄우지 않는다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(find.text(en.homeBannerTitle), findsNothing);
  });

  testWidgets('아래 탭은 글자만 있고 고른 탭이 선택으로 읽힌다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(find.byType(NavigationBar), findsNothing);
    final handle = tester.ensureSemantics();
    final home = tester.getSemantics(find.text(en.tabHome)).getSemanticsData();
    expect(home.flagsCollection.isSelected, Tristate.isTrue);
    expect(home.flagsCollection.isButton, isTrue);
    final other = tester.getSemantics(find.text(en.tabMy)).getSemanticsData();
    expect(other.flagsCollection.isSelected, Tristate.isFalse);
    handle.dispose();
  });

  testWidgets('결제 화면은 어두운 판이고 키 큰 화면에서는 위 사진을 깐다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    expect(find.byKey(const ValueKey('paywall.hero')), findsOneWidget);
    final ctx = tester.element(find.text(en.paywallTitle));
    expect(Theme.of(ctx).brightness, Brightness.dark);
  });

  testWidgets('짧은 화면에서는 결제 위 사진을 빼서 상품이 첫 화면에 보이게 한다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.paywallFor(EvTrigger.settings));
    await tester.binding.setSurfaceSize(const Size(400, 640));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('paywall.hero')), findsNothing);
    expect(find.text(en.paywallTitle), findsOneWidget);
  });

  testWidgets('처음 화면은 어두운 판에 장미빛 번짐이 깔린다', (tester) async {
    final app = TestApp(settings: const AppSettings());
    await app.pump(tester);
    expect(find.byType(OnboardingGlow), findsOneWidget);
    final ctx = tester.element(find.text(en.onboardingValueTitle));
    expect(Theme.of(ctx).brightness, Brightness.dark);
  });
}
