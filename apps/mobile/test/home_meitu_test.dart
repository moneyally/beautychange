import 'dart:ui' show Tristate;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/camera/camera_controller.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/editor_page.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 메이투 배치 손질 (오너 2026-12-21): 홈 도구 칸·큰 버튼·배너, 글자 탭, 결제 위 사진, 처음 화면 번짐.
void main() {
  testWidgets('꾸미기를 누르면 사진을 고른 뒤 그 묶음이 펼쳐진 편집기가 열린다', (tester) async {
    final app = TestApp(extraPrefs: {galleryPromptedKey: true})..systemPickResult = '/fake/a.jpg';
    await app.pump(tester);
    await tester.tap(find.byKey(const ValueKey('home.go.decor')));
    await tester.pumpAndSettle();
    expect(app.systemPicks, 1);
    expect(tester.widget<EditorPage>(find.byType(EditorPage)).category, ToolCategory.decor);
  });

  testWidgets('카메라 카드 8개: 누르면 그 카메라로 바로 찍기, 그 카메라로 찍은 내 사진이 있으면 그 사진이 카드에', (tester) async {
    final t = DateTime(2026, 12, 25);
    final digicam = builtInCameras.firstWhere((c) => c.id == 'digicam');
    var stack = EditStack.empty;
    for (final op in lookOps(
      digicam.filterId,
      100,
      {...digicam.ops}..remove('filter.lut'),
      at: t,
    )) {
      stack = stack.apply(op);
    }
    // 같은 필터라도 카메라로 찍은 게 아니면 그 카메라 사진이 아니다.
    final plain = EditStack.empty.apply(
      EditOp(
        id: 'f',
        type: 'filter.lut',
        params: {'filter': digicam.filterId, 'amount': 80},
        createdAt: t,
      ),
    );
    Project project(String id, EditStack s) =>
        Project(id: id, sourcePath: '/fake/$id.jpg', stack: s, createdAt: t, updatedAt: t);
    tallPhone(width: 300);
    final app = TestApp(projects: [project('plain', plain), project('mine', stack)]);
    await app.pump(tester);
    expect(find.byKey(const ValueKey('home.camera.mine.mine')), findsNothing, reason: '아직 옆에');
    final list = find.descendant(
      of: find.byKey(const ValueKey('home.cameras')),
      matching: find.byType(Scrollable),
    );
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('home.camera.digicam')),
      80,
      scrollable: list,
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('home.camera.mine.mine')), findsOneWidget);
    expect(find.byKey(const ValueKey('home.camera.mine.plain')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('home.camera.digicam')));
    await tester.pumpAndSettle();
    expect(app.container.read(cameraControllerProvider).camera, digicam);
  });

  testWidgets('내 필름: 비었으면 누르면 사진 고르기, 있으면 누른 사진을 이어서 고친다', (tester) async {
    tallPhone();
    final empty = TestApp(extraPrefs: {galleryPromptedKey: true})..systemPickResult = '/fake/a.jpg';
    await empty.pump(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('home.film.empty')));
    await tester.tap(find.byKey(const ValueKey('home.film.empty')));
    await tester.pumpAndSettle();
    expect(find.byType(EditorPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    final t = DateTime(2026, 12, 25);
    final app = TestApp(
      projects: [
        for (var i = 0; i < 10; i++)
          Project(
            id: 'p$i',
            sourcePath: '/fake/p$i.jpg',
            stack: EditStack.empty,
            createdAt: t,
            updatedAt: t.subtract(Duration(days: i)),
          ),
      ],
    );
    await app.pump(tester);
    expect(find.byKey(const ValueKey('home.film.empty')), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('home.film.p7')));
    expect(find.byKey(const ValueKey('home.film.p8')), findsNothing, reason: '여덟 장까지');
    await tester.tap(find.byKey(const ValueKey('home.film.p7')));
    await tester.pumpAndSettle();
    expect(tester.widget<EditorPage>(find.byType(EditorPage)).projectId, 'p7');
  });

  testWidgets('아래 탭 한가운데 셔터: 어느 탭에서든 카메라를 연다, 탭이 셋이어도 가운데다', (tester) async {
    for (final ai in [true, false]) {
      final app = TestApp(aiApi: ai ? FakeAiApi() : null);
      await app.pump(tester, location: Routes.my);
      final shutter = find.byKey(const ValueKey('tab.shutter'));
      final width = tester.getSize(find.byType(TextTabBar)).width;
      expect(tester.getCenter(shutter).dx, closeTo(width / 2, 1));
      await tester.tap(shutter);
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.camera);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('왼쪽 위는 앱 이름 글자 대신 아이콘이고, 읽어 주기는 앱 이름이다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(find.byKey(const ValueKey('home.mark')), findsOneWidget);
    expect(find.text(en.appName), findsNothing);
    expect(find.bySemanticsLabel(en.appName), findsOneWidget);
    final mark = tester.getTopLeft(find.byKey(const ValueKey('home.mark')));
    expect(mark.dx, lessThan(40), reason: '왼쪽 위');
    // 네모 + 와 반짝이 그림은 안 쓴다 (AI 티).
    for (final icon in [Icons.add_box_outlined, Icons.auto_awesome, Icons.auto_awesome_outlined]) {
      expect(find.byIcon(icon), findsNothing);
    }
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

  testWidgets('결제 화면은 어두운 판이고 키 큰 화면에서는 PRO 필터 사진 줄이 있다', (tester) async {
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

  testWidgets('처음 화면: 이름을 누르거나 사진을 밀면 카메라가 바뀐다', (tester) async {
    final app = TestApp(settings: const AppSettings());
    await app.pump(tester);
    expect(find.text(en.onboardingValueTitle(builtInCameras.length)), findsOneWidget);
    bool on(int i) => tester
        .widget<Semantics>(
          find
              .ancestor(
                of: find.byKey(ValueKey('onboarding.camera.${builtInCameras[i].id}')),
                matching: find.byType(Semantics),
              )
              .first,
        )
        .properties
        .selected!;
    expect(on(0), isTrue);
    await tester.tap(find.byKey(ValueKey('onboarding.camera.${builtInCameras[1].id}')));
    await tester.pumpAndSettle();
    expect((on(0), on(1)), (false, true));
    final photo = find.byKey(const ValueKey('onboarding.photo'));
    await tester.fling(photo, const Offset(-200, 0), 800);
    await tester.pumpAndSettle();
    expect(on(2), isTrue);
    await tester.fling(photo, const Offset(200, 0), 800);
    await tester.pumpAndSettle();
    expect(on(1), isTrue);
  });
}
