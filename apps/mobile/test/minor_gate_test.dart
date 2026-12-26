import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('만 14세 미만이면 사용 기록을 남기지 않는다', (tester) async {
    final kid = DateTime.now().year - 10;
    final app = TestApp(settings: AppSettings(onboardingDone: true, birthYear: kid));
    await app.pump(tester);
    app.container.read(analyticsProvider).onboardingComplete();
    expect(app.analytics.named('onboarding_complete'), isEmpty);
  });

  testWidgets('만 14세 이상이면 사용 기록을 남긴다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    app.container.read(analyticsProvider).onboardingComplete();
    expect(app.analytics.named('onboarding_complete'), hasLength(1));
  });

  testWidgets('나이를 고치면 그 뒤 기록부터 바로 따른다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    app.container
        .read(appSettingsProvider.notifier)
        .update((s) => s.copyWith(birthYear: DateTime.now().year - 10));
    app.container.read(analyticsProvider).onboardingComplete();
    expect(app.analytics.named('onboarding_complete'), isEmpty);
  });

  group('나이를 고르기 전', () {
    Future<TestApp> toAge(WidgetTester tester) async {
      final app = TestApp(settings: const AppSettings());
      await app.pump(tester, location: Routes.onboarding);
      await tester.tap(find.text(en.onboardingStartButton));
      await tester.pumpAndSettle();
      return app;
    }

    Future<void> pick(WidgetTester tester, int y) async {
      final wheel = tester.widget<ListWheelScrollView>(find.byType(ListWheelScrollView));
      (wheel.controller! as FixedExtentScrollController).jumpToItem(DateTime.now().year - 4 - y);
      await tester.pumpAndSettle();
      await tester.tap(find.text(en.onboardingAgeContinue));
      await tester.pumpAndSettle();
    }

    testWidgets('기록은 들고만 있다가, 써도 되는 나이면 차례대로 보낸다', (tester) async {
      final app = await toAge(tester);
      expect(app.analytics.events, isEmpty);
      await pick(tester, DateTime.now().year - 20);
      final names = [for (final e in app.analytics.events) e.$1];
      expect(names, containsAllInOrder(['session_start', 'onboarding_step_view']));
      expect({for (final e in app.analytics.named('onboarding_step_view')) e['step']}, {0, 1});
      expect(names, contains('onboarding_complete'));
    });

    testWidgets('어린 나이를 고르면 그때까지의 기록을 버리고, 아무것도 보내지 않는다', (tester) async {
      final app = await toAge(tester);
      await pick(tester, DateTime.now().year - 12);
      expect(find.text(en.onboardingTooYoungTitle), findsOneWidget);
      expect(app.analytics.events, isEmpty);
      // 잘못 골라서 다시 고르면 그 뒤 것만 남는다.
      await tester.tap(find.text(en.onboardingTooYoungButton));
      await tester.pumpAndSettle();
      await pick(tester, DateTime.now().year - 20);
      expect(app.analytics.named('session_start'), isEmpty);
      expect(app.analytics.named('onboarding_step_view'), hasLength(1));
      expect(app.analytics.named('onboarding_complete'), hasLength(1));
    });
  });
}
