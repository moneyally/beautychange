import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('설정 스위치는 바로 저장된다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.settings);
    expect(find.text(en.cameraHighQualityHint), findsOneWidget);
    final keep = find.widgetWithText(SwitchListTile, en.settingsKeepLocation);
    await tester.scrollUntilVisible(keep, 200);
    await tester.tap(keep);
    await tester.pumpAndSettle();
    expect(app.container.read(appSettingsProvider).keepLocation, isTrue);
  });

  testWidgets('로그인하지 않았으면 계정 삭제 항목이 없다', (tester) async {
    final app = TestApp();
    await app.pump(tester, location: Routes.settings);
    expect(find.text(en.accountDeleteTitle), findsNothing);
  });

  test('설정은 JSON 으로 오가도 같다', () {
    const s = AppSettings(
      onboardingDone: true,
      birthYear: 2001,
      highQualityCapture: true,
      favoriteFilters: ['a', 'b'],
      intensities: {'a@front': 40},
    );
    final back = AppSettings.fromJson(s.toJson());
    expect(back.toJson(), s.toJson());
  });

  test('나이대는 생일이 안 지났다고 보고 낮게 잡는다', () {
    const s = AppSettings(birthYear: 2012);
    // 2026년에 2012년생은 만 13~14세. 보호 정책은 낮은 쪽(13)으로 본다.
    expect(s.ageBand(DateTime(2026, 12, 20)), AgeBand.under14);
  });
}
