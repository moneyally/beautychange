import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

/// 올해 15살이 되는 사람부터 쓴다 (ADR 0044).
void main() {
  final year = DateTime.now().year;

  Future<TestApp> toAge(WidgetTester tester) async {
    final app = TestApp(settings: const AppSettings());
    await app.pump(tester, location: Routes.onboarding);
    await tester.tap(find.text(en.onboardingStartButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.onboardingSkip));
    await tester.pumpAndSettle();
    return app;
  }

  Future<void> pick(WidgetTester tester, int y) async {
    final wheel = tester.widget<ListWheelScrollView>(find.byType(ListWheelScrollView));
    (wheel.controller! as FixedExtentScrollController).jumpToItem(year - 4 - y);
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.onboardingAgeContinue));
    await tester.pumpAndSettle();
  }

  testWidgets('올해 14살이면 시작하지 못하고, 고른 해는 남기지 않고, 다시 고를 수 있다', (tester) async {
    final app = await toAge(tester);
    await pick(tester, year - 14);
    expect(find.text(en.onboardingTooYoungTitle), findsOneWidget);
    expect(find.text(en.onboardingPickButton), findsNothing);
    final settings = app.container.read(appSettingsProvider);
    expect((settings.birthYear, settings.onboardingDone), (null, false));

    await tester.tap(find.text(en.onboardingTooYoungButton));
    await tester.pumpAndSettle();
    expect(find.text(en.onboardingAgeTitle), findsOneWidget);
    await pick(tester, year - 15);
    expect(find.text(en.onboardingPickTitle), findsOneWidget);
    expect(app.container.read(appSettingsProvider).birthYear, year - 15);
  });

  for (final (name, age, guardian) in [('15살', 15, true), ('20살', 20, false)]) {
    testWidgets('첫 AI 동의: $name 은 보호자 확인 단추 ${guardian ? '있음' : '없음'}', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(
        aiApi: api,
        extraPrefs: {galleryPromptedKey: true},
        settings: AppSettings(onboardingDone: true, birthYear: year - age),
      )..systemPickResult = '/fake/a.jpg';
      await app.pump(tester, location: Routes.aiTemplateWith('studio_profile'));
      await tester.ensureVisible(find.text(en.aiSlotAddButton).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.aiSlotAddButton).first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(en.aiGenerateButton));
      await tester.tap(find.text(en.aiGenerateButton));
      await tester.pumpAndSettle();
      expect(find.text(en.aiConsentGuardianAccept), guardian ? findsOneWidget : findsNothing);
      expect(find.textContaining(en.aiConsentGuardian), guardian ? findsOneWidget : findsNothing);
      expect(find.text(en.aiConsentAccept), guardian ? findsNothing : findsOneWidget);
      await tester.tap(find.text(en.commonLater));
      await tester.pumpAndSettle();
      expect((app.container.read(aiConsentProvider), api.created.length), (false, 0));
    });
  }
}
