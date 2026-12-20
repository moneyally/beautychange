import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
