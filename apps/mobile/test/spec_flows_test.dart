import 'dart:convert';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/features/ai/ai_template_page.dart';
import 'package:beautychange/features/templates/templates_page.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 설계서 docs/design/SCREENS_SPEC.md — 막다른 곳·빈 탭·이름 맞추기·누름 반응.
void main() {
  Map<String, Object> history(List<Map<String, Object?>> entries) => {
    'ai.history.v1': jsonEncode(entries),
  };

  testWidgets('누르는 동안 카드가 살짝 작아지고 떼면 돌아온다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Center(child: BcPressable(child: SizedBox.square(dimension: 100))),
      ),
    );
    double scale() => tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
    final g = await tester.startGesture(tester.getCenter(find.byType(BcPressable)));
    await tester.pump();
    expect(scale(), BcPressable.pressedScale);
    await g.up();
    await tester.pump();
    expect(scale(), 1);
  });

  testWidgets('동작 줄이기가 켜져 있으면 누름 반응으로 크기를 바꾸지 않는다', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: Center(child: BcPressable(child: SizedBox.square(dimension: 100))),
        ),
      ),
    );
    final g = await tester.startGesture(tester.getCenter(find.byType(BcPressable)));
    await tester.pump();
    expect(tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale, 1);
    await g.up();
  });

  testWidgets('홈 묶음 줄의 모두 보기는 템플릿 탭을 그 묶음이 골라진 채 연다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester);
    final seeAll = find.text(en.aiTplSeeAllButton).first;
    await tester.scrollUntilVisible(seeAll, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(seeAll);
    await tester.pumpAndSettle();
    expect(app.container.read(aiTemplatesCategoryProvider), 'ai:profile');
    expect(find.byKey(const ValueKey('templates.category.chip')), findsOneWidget);
  });

  testWidgets('AI 보관함이 비었으면 템플릿 보러 가기 버튼이 있다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi());
    await app.pump(tester, location: Routes.aiHistory);
    await tester.tap(find.text(en.aiHistoryEmptyButton));
    await tester.pumpAndSettle();
    expect(find.byType(TemplatesPage), findsOneWidget);
  });

  testWidgets('AI 보관함의 실패한 칸을 누르면 같은 템플릿 화면이 열린다', (tester) async {
    final app = TestApp(
      aiApi: FakeAiApi(),
      extraPrefs: history([
        {
          'job': 'job-x',
          'template': 'studio_profile',
          'at': 0,
          'paths': <String>[],
          'status': 'failed',
        },
      ]),
    );
    await app.pump(tester, location: Routes.aiHistory);
    await tester.tap(find.bySemanticsLabel(RegExp(en.aiHistoryFailed)));
    await tester.pumpAndSettle();
    expect(tester.widget<AiTemplatePage>(find.byType(AiTemplatePage)).templateId, 'studio_profile');
  });

  testWidgets('편집기가 사진을 못 열면 다시 시도 버튼이 있다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.editorWith(project: 'nope'));
    expect(find.text(en.commonRetry), findsOneWidget);
    await tester.tap(find.text(en.commonRetry));
    await tester.pumpAndSettle();
    expect(find.text(en.commonRetry), findsOneWidget);
  });

  testWidgets('평생 이용권이면 구독 칸은 누를 수 없다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.my);
    app.container.read(entitlementsProvider.notifier).entitlements = const Entitlements(
      isPro: true,
      lifetime: true,
    );
    await tester.pumpAndSettle();
    // 관리할 구독이 없다 → 카드에 버튼도 없고 카드를 눌러도 아무 데도 가지 않는다 (빈 탭 금지).
    expect(find.byKey(const ValueKey('my.pass.button')), findsNothing);
    final card = tester.widget<InkWell>(
      find.descendant(of: find.byKey(const ValueKey('my.pass')), matching: find.byType(InkWell)),
    );
    expect(card.onTap, isNull);
  });

  testWidgets('처음 화면에서 시스템 뒤로를 누르면 앞 단계로 간다', (tester) async {
    final app = TestApp(settings: const AppSettings());
    await app.pump(tester);
    await tester.tap(find.text(en.onboardingStartButton));
    await tester.pumpAndSettle();
    expect(find.text(en.onboardingGoalTitle), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(en.onboardingValueTitle), findsOneWidget);
  });
}
