import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

AppLocalizations _l(WidgetTester t) => AppLocalizations.of(t.element(find.byType(Scaffold).first));

/// 아래 탭 줄 글자들 (순서대로).
List<String> _tabs(WidgetTester tester) => [
  for (final t in tester.widgetList<Text>(
    find.descendant(of: find.byType(TextTabBar), matching: find.byType(Text)),
  ))
    t.data ?? '',
];

void main() {
  group('아래 탭', () {
    testWidgets('AI 서버가 있는 빌드: 홈·템플릿·AI·나 네 칸, 카메라·프로젝트 칸은 없다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      final l = _l(tester);
      expect(_tabs(tester), [l.tabHome, l.tabTemplates, l.tabAi, l.tabMy]);
      await tester.tap(find.descendant(of: find.byType(TextTabBar), matching: find.text(l.tabAi)));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.ai);
      expect(find.text(l.aiTabTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AI 서버가 없는 빌드: AI 칸 없이 세 칸 (빈 탭 금지)', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      final l = _l(tester);
      expect(_tabs(tester), [l.tabHome, l.tabTemplates, l.tabMy]);
      await tester.tap(find.descendant(of: find.byType(TextTabBar), matching: find.text(l.tabMy)));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.my);
    });

    testWidgets('나 → 작업: 프로젝트와 AI 보관함 두 칸', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.my);
      final l = _l(tester);
      await tester.tap(find.byKey(const ValueKey('my.works')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.projects);
      expect(find.text(l.myWorks), findsOneWidget);
      expect(find.widgetWithText(Tab, l.projectsTitle), findsOneWidget);
      await tester.tap(find.widgetWithText(Tab, l.aiHistoryTitle));
      await tester.pumpAndSettle();
      expect(find.text(l.aiHistoryEmpty), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('AI 가 없으면 작업은 프로젝트만', (tester) async {
      final app = TestApp();
      await app.pump(tester, location: Routes.projects);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text(_l(tester).projectsEmpty), findsOneWidget);
    });

    testWidgets('홈의 AI 칸은 AI 탭으로, 작업 칸은 나 → 작업으로', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      await tester.tap(find.byKey(const ValueKey('home.go.ai')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.ai);
      app.router.go(Routes.home);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('home.go.projects')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.projects);
    });
  });

  group('AI 탭', () {
    testWidgets('예시 말을 누르면 입력줄에 들어가고, 사진 없이 보내면 사진부터 고르게 한다', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(aiApi: api, extraPrefs: {galleryPromptedKey: true})
        ..systemPickResult = '/fake/a.jpg';
      await app.pump(tester, location: Routes.ai);
      final l = _l(tester);
      final send = find.byKey(const ValueKey('ai.tab.send'));
      expect(tester.widget<IconButton>(send).onPressed, isNull, reason: '말이 없으면 못 보냄');
      await tester.tap(find.byKey(const ValueKey('ai.tab.example.0')));
      await tester.pumpAndSettle();
      expect(find.text(l.aiTabExampleSky), findsWidgets);
      expect(tester.widget<IconButton>(send).onPressed, isNotNull);
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(app.systemPicks, 1);
      expect(api.created, isEmpty, reason: '사진이 없으면 서버로 보내지 않는다');
      expect(find.byKey(const ValueKey('ai.tab.credits')), findsOneWidget);
    });

    testWidgets('사진과 말을 넣고 보내면 말로 고치기 한 장을 그 말 그대로 만들고 만드는 중 화면으로', (tester) async {
      final dir = Directory.systemTemp.createTempSync('bc_ai_tab');
      addTearDown(() => dir.deleteSync(recursive: true));
      final photo = '${dir.path}/a.png';
      File(photo).writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 30)));
      final api = FakeAiApi();
      final app = TestApp(aiApi: api, extraPrefs: {galleryPromptedKey: true, 'ai.consent.v1': true})
        ..systemPickResult = photo;
      await app.pump(tester, location: Routes.ai);
      await tester.tap(find.byKey(const ValueKey('ai.tab.photo')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('ai.tab.input')), '  하늘을 노을로  ');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ai.tab.send')));
      // 파일 읽기·줄이기는 진짜 시간에 끝난다.
      for (var i = 0; i < 20 && api.created.isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pump();
      }
      // 만드는 중 화면은 계속 움직이므로 settle 대신 몇 장면만.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      final req = api.created.single;
      expect(req.template, 'free_edit');
      expect(req.prompt, '하늘을 노을로');
      expect(req.variants, 1);
      expect(req.images, hasLength(1));
      expect(app.router.state.matchedLocation, Routes.aiJob);
    });

    testWidgets('만 14세 미만: 말로 고치기 입력줄·예시 없이 템플릿만', (tester) async {
      final kid = DateTime.now().year - 10;
      final app = TestApp(
        aiApi: FakeAiApi(),
        settings: AppSettings(onboardingDone: true, birthYear: kid),
      );
      await app.pump(tester, location: Routes.ai);
      final l = _l(tester);
      expect(find.byKey(const ValueKey('ai.tab.input')), findsNothing);
      expect(find.byKey(const ValueKey('ai.tab.example.0')), findsNothing);
      expect(find.text(l.aiTabTitleTemplates), findsOneWidget);
      expect(app.container.read(aiTemplatesProvider), isNotEmpty);
    });

    testWidgets('보관함에서 다시 연 말로 고치기는 말을 적어야 만들기가 눌린다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi(), extraPrefs: {galleryPromptedKey: true})
        ..systemPickResult = '/fake/a.jpg';
      await app.pump(tester, location: Routes.aiTemplateWith('free_edit'));
      final l = _l(tester);
      await tester.tap(find.text(l.aiSlotAddButton).first);
      await tester.pumpAndSettle();
      final make = find.widgetWithText(FilledButton, l.aiGenerateButton);
      expect(tester.widget<FilledButton>(make).onPressed, isNull, reason: '사진만으로는 할 일이 없다');
      expect(find.text(l.aiFreeEditPromptLabel), findsOneWidget);
      await tester.enterText(find.byType(TextField), '하늘을 노을로');
      await tester.pump();
      expect(tester.widget<FilledButton>(make).onPressed, isNotNull);
    });

    testWidgets('보관함 단추는 AI 보관함으로', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.ai);
      await tester.tap(find.byKey(const ValueKey('ai.tab.history')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.aiHistory);
    });
  });
}
