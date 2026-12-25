// 계정 화면과 비밀번호 바꾸기를 찍는다. OUT=출력 폴더.
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/support/fake_ai_api.dart';
import '../test/support/test_app.dart';
import 'shot_kit.dart';

void main() {
  setUpAll(shotFonts);

  testWidgets('계정 화면', (tester) async {
    final out = Platform.environment['OUT'] ?? 'out';
    tester.platformDispatcher.localesTestValue = const [Locale('ko', 'KR')];
    addTearDown(tester.platformDispatcher.clearLocalesTestValue);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final api = FakeAiApi()..provider = 'password';
    api.accountDevices = [
      ...api.accountDevices,
      (id: 'd-2', platform: 'android', lastSeen: DateTime.utc(2026, 12, 20), current: false),
      (id: 'd-3', platform: 'ios', lastSeen: DateTime.utc(2026, 11, 2), current: false),
    ];
    final app = TestApp(
      aiApi: api,
      login: FakeLogin(
        available: const [LoginProvider.apple, LoginProvider.google, LoginProvider.kakao],
      ),
      extraPrefs: {AccountNotifier.cacheKey: 'password'},
    );
    Future<void> shot(String name) => expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile(File('$out/account_$name.png').absolute.uri),
    );
    await app.pump(tester, location: Routes.account);
    await tester.pumpAndSettle();
    await shot('1');
    await tester.tap(find.byKey(const ValueKey('account.link.kakao')));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await shot('2');
    await tester.tap(find.byKey(const ValueKey('account.password')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('password.current')), 'blue-sky');
    await tester.enterText(find.byKey(const ValueKey('password.next')), 'short');
    await tester.tap(find.byKey(const ValueKey('password.submit')));
    await tester.pumpAndSettle();
    await shot('3');
  });
}
