import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 맨 위 시계 글자가 배경에 묻히지 않는다 (2026-12-24 아이폰 흉내 폰: 어두운 홈에서 시계가 까맣게 묻혔다).
void main() {
  Future<Brightness?> clock(WidgetTester tester, AppSettings s, String route) async {
    await TestApp(settings: s).pump(tester, location: route);
    await tester.pumpAndSettle();
    return SystemChrome.latestStyle?.statusBarIconBrightness;
  }

  for (final (name, route) in [
    ('홈', Routes.home),
    ('작업', Routes.projects),
    ('설정', Routes.settings),
  ]) {
    testWidgets('$name: 어두운 화면엔 흰 시계, 밝은 화면엔 어두운 시계', (tester) async {
      AppSettings on(AppThemeMode m) =>
          AppSettings(onboardingDone: true, birthYear: 1998, themeMode: m);
      expect(await clock(tester, on(AppThemeMode.dark), route), Brightness.light);
      await tester.pumpWidget(const SizedBox());
      expect(await clock(tester, on(AppThemeMode.light), route), Brightness.dark);
    });
  }

  testWidgets('처음 화면은 어두운 설정이어도 사진의 밝은 하늘 위라 검은 시계', (tester) async {
    const s = AppSettings(themeMode: AppThemeMode.dark);
    expect(await clock(tester, s, Routes.onboarding), Brightness.dark);
  });
}
