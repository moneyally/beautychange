import 'package:beautychange/app/router.dart';
import 'package:beautychange/app/tab_bar.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

AppLocalizations _l(WidgetTester t) => AppLocalizations.of(t.element(find.byType(Scaffold).first));

/// 아래 탭 이름들 (순서대로).
List<String> _tabs(WidgetTester tester) => [
  for (final t in tester.widget<BcTabBar>(find.byType(BcTabBar)).tabs) t.label,
];

Finder _tab(String label) => find.byKey(ValueKey('tab.$label'));

void main() {
  group('아래 탭', () {
    testWidgets('AI 서버가 있는 빌드: 홈·템플릿·AI·나 네 칸, 카메라·프로젝트 칸은 없다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      final l = _l(tester);
      expect(_tabs(tester), [l.tabHome, l.tabTemplates, l.tabAi, l.tabMy]);
      await tester.tap(_tab(l.tabAi));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.ai);
      expect(find.text(l.aiTabTitle), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('탭은 글자를 안 그리지만 이름을 읽어 주고, 고른 칸만 고름으로 읽힌다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester);
      final l = _l(tester);
      final handle = tester.ensureSemantics();
      expect(find.descendant(of: find.byType(BcTabBar), matching: find.byType(Text)), findsNothing);
      expect(
        tester.getSemantics(_tab(l.tabHome)),
        isSemantics(label: l.tabHome, isButton: true, isSelected: true, hasTapAction: true),
      );
      expect(
        tester.getSemantics(_tab(l.tabMy)),
        isSemantics(label: l.tabMy, isButton: true, isSelected: false, hasTapAction: true),
      );
      for (final t in [l.tabHome, l.tabTemplates, l.tabAi, l.tabMy]) {
        final size = tester.getSize(_tab(t));
        expect(size.width >= 48 && size.height >= 48, isTrue, reason: '$t $size');
      }
      handle.dispose();
    });

    testWidgets('AI 서버가 없는 빌드: AI 칸 없이 세 칸 (빈 탭 금지)', (tester) async {
      final app = TestApp();
      await app.pump(tester);
      final l = _l(tester);
      expect(_tabs(tester), [l.tabHome, l.tabTemplates, l.tabMy]);
      await tester.tap(_tab(l.tabMy));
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

    testWidgets('홈의 AI 칸은 AI 탭으로, [모두 보기]는 나 → 내가 만든 사진으로', (tester) async {
      tallPhone();
      final t = DateTime(2026, 12, 25);
      final app = TestApp(
        aiApi: FakeAiApi(),
        projects: [
          Project(
            id: 'p',
            sourcePath: '/fake/p.jpg',
            stack: EditStack.empty,
            createdAt: t,
            updatedAt: t,
          ),
        ],
      );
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

    testWidgets('왼쪽 위 ≡ 서랍의 보관함 단추는 AI 보관함으로', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.ai);
      await tester.tap(find.byKey(const ValueKey('ai.tab.drawer')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('ai.drawer')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ai.drawer.history')));
      await tester.pumpAndSettle();
      expect(app.router.state.matchedLocation, Routes.aiHistory);
    });
  });
}
