import 'package:beautychange/core/settings/app_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

void main() {
  testWidgets('온보딩을 마치지 않았으면 온보딩으로 보낸다', (tester) async {
    final app = TestApp(settings: const AppSettings());
    await app.pump(tester);
    expect(find.text(en.onboardingStartButton), findsOneWidget);
    expect(find.text(en.tabHome), findsNothing);
  });

  testWidgets('온보딩을 마쳤으면 홈 탭에서 시작한다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    expect(find.text(en.homeCamerasTitle), findsOneWidget);
    expect(find.byKey(ValueKey('tab.${en.tabTemplates}')), findsOneWidget);
  });

  testWidgets('탭을 오가면 각 탭 화면이 열린다', (tester) async {
    final app = TestApp();
    await app.pump(tester);
    await tester.tap(find.byKey(ValueKey('tab.${en.tabTemplates}')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('templates.search')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('tab.${en.tabMy}')));
    await tester.pumpAndSettle();
    expect(find.text(en.myPassFreeBody), findsOneWidget);
  });
}
