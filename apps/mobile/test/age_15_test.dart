import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/widgets/photo_pick.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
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
    final settings = app.container.read(appSettingsProvider);
    expect((settings.birthYear, settings.onboardingDone), (null, false));

    await tester.tap(find.text(en.onboardingTooYoungButton));
    await tester.pumpAndSettle();
    expect(find.text(en.onboardingAgeTitle), findsOneWidget);
    await pick(tester, year - 15);
    // 고르면 바로 홈이다 (더 묻지 않는다).
    expect(app.router.state.uri.path, Routes.home);
    final done = app.container.read(appSettingsProvider);
    expect((done.birthYear, done.onboardingDone), (year - 15, true));
  });

  testWidgets('고른 해가 칸 안에 있고 나머지는 옅다. 보이는 해를 눌러도 골라진다', (tester) async {
    final app = await toAge(tester);
    final slot = tester.getRect(find.byKey(const ValueKey('onboarding.year.slot')));
    Text text(int y) => tester.widget<Text>(find.text(en.onboardingAgeYear(y)));
    int chosen() => [
      for (final t in tester.widgetList<Text>(find.byType(Text)))
        if (int.tryParse(t.data ?? '') case final y?)
          if (slot.contains(tester.getCenter(find.text(t.data!)))) y,
    ].single;
    final first = chosen();
    expect(text(first).style!.color, isNot(text(first - 1).style!.color));
    expect(text(first).style!.fontSize, greaterThan(text(first - 1).style!.fontSize!));
    // 다섯 줄 바퀴만 보인다 (화면을 다 채우면 어느 것이 고른 해인지 모른다).
    expect(tester.getSize(find.byType(ListWheelScrollView)).height, slot.height * 5);

    await tester.tapAt(slot.center + Offset(0, slot.height));
    await tester.pumpAndSettle();
    expect(chosen(), first - 1);
    await tester.tap(find.text(en.onboardingAgeContinue));
    await tester.pumpAndSettle();
    expect(app.container.read(appSettingsProvider).birthYear, first - 1);
  });

  test('태어난 해에는 천 단위 쉼표가 없다', () {
    final ko = lookupAppLocalizations(const Locale('ko'));
    expect((ko.onboardingAgeYear(2013), en.onboardingAgeYear(2013)), ('2013년', '2013'));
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
