import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 템플릿 탭 마켓 모양 (오너 2026-12-21 '클링처럼'): 묶음 줄 · 표지 카드 · 예시 사진.
void main() {
  final withCover = builtInAiTemplates.where((t) => t.cover != null).toList();
  final noCover = builtInAiTemplates.where((t) => t.cover == null).toList();

  Future<TestApp> openTemplates(WidgetTester tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester);
    app.router.go(Routes.templates);
    await tester.pumpAndSettle();
    return app;
  }

  test('표지가 적힌 템플릿의 사진은 앱 안에 실제로 있다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    expect(withCover, isNotEmpty);
    for (final t in withCover) {
      final data = await rootBundle.load(t.cover!);
      expect(data.lengthInBytes, greaterThan(1000), reason: t.id);
    }
  });

  testWidgets('전체에서는 엇갈린 격자 맨 위에 AI 표지 카드가 보인다', (tester) async {
    await openTemplates(tester);
    final first = builtInAiTemplates.first;
    expect(first.cover, isNotNull);
    expect(find.byKey(ValueKey('aiCover.${first.id}')), findsOneWidget);
    expect(find.byType(AiCoverCard), findsWidgets);
  });

  testWidgets('표지가 없는 템플릿은 빈 칸이 아니라 묶음 색 카드로 보인다', (tester) async {
    expect(noCover, isNotEmpty, reason: '모두 채워지면 이 시험은 지워도 된다');
    await openTemplates(tester);
    final key = find.byKey(ValueKey('aiCover.fallback.${noCover.first.id}'));
    await tester.scrollUntilVisible(key, 200, scrollable: find.byType(Scrollable).first);
    expect(key, findsOneWidget);
  });

  testWidgets('분류 시트에서 묶음을 고르면 그 묶음 카드만 보인다', (tester) async {
    await openTemplates(tester);
    final profile = builtInAiTemplates.where((t) => t.category == 'profile' && t.listed).toList();
    expect(profile.length, greaterThan(1));
    await tester.tap(find.byKey(const ValueKey('templates.categories')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('templates.sheet.ai:profile')));
    await tester.pumpAndSettle();
    // 격자는 보이는 카드만 만든다 → 보이는 것은 모두 그 묶음, 끝까지 내리면 마지막 카드도 있다.
    final shown = tester.widgetList<AiCoverCard>(find.byType(AiCoverCard));
    expect(shown, isNotEmpty);
    expect(shown.every((c) => c.template.category == 'profile'), isTrue);
    expect(find.byKey(const ValueKey('templates.card.f:${'portrait_neutral'}')), findsNothing);
    final last = find.byKey(ValueKey('templates.card.ai:${profile.last.id}'));
    await tester.scrollUntilVisible(last, 200, scrollable: find.byType(Scrollable).first);
    expect(last, findsOneWidget);
    expect(find.text(en.aiTplCafeSnap), findsNothing);
  });

  testWidgets('표지 카드를 누르면 예시 사진과 예시 안내가 있는 템플릿 화면이 열린다', (tester) async {
    await openTemplates(tester);
    final t = withCover.first;
    await tester.tap(find.byKey(ValueKey('aiCover.${t.id}')));
    await tester.pumpAndSettle();
    expect(find.text(en.aiGenerateButton), findsOneWidget);
    expect(find.text(en.aiTplSampleBadge), findsOneWidget);
    expect(find.text(en.aiTplSampleNote), findsOneWidget);
    expect(find.byKey(ValueKey('aiCover.${t.id}')), findsOneWidget);
  });

  testWidgets('표지가 없는 템플릿 화면에는 예시 표시를 띄우지 않는다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester, location: Routes.aiTemplateWith(noCover.first.id));
    expect(find.text(en.aiGenerateButton), findsOneWidget);
    expect(find.text(en.aiTplSampleBadge), findsNothing);
    expect(find.text(en.aiTplSampleNote), findsNothing);
  });
}
