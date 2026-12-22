// 계정 (ADR 0026): 나 탭 계정 줄 · 로그인 시트 · 계정 화면 · 로그아웃 · 계정 삭제.
import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<TestApp> _signedIn(WidgetTester tester, {FakeAiApi? api, String provider = 'apple'}) async {
  final ai = (api ?? FakeAiApi())..provider = provider;
  final app = TestApp(
    aiApi: ai,
    login: FakeLogin(available: [LoginProvider.apple, LoginProvider.google]),
    extraPrefs: {AccountNotifier.cacheKey: provider},
  );
  await app.pump(tester, location: Routes.my);
  return app;
}

void main() {
  group('나 탭 계정 줄', () {
    testWidgets('이 기기에서 쓸 로그인 방식이 없으면 줄이 없다', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.my);
      expect(find.byKey(const ValueKey('my.login')), findsNothing);
      expect(find.byKey(const ValueKey('my.account')), findsNothing);
    });

    testWidgets('서버가 없는 빌드는 로그인 방식이 있어도 줄이 없다', (tester) async {
      final app = TestApp(login: FakeLogin(available: [LoginProvider.google]));
      await app.pump(tester, location: Routes.my);
      expect(find.byKey(const ValueKey('my.login')), findsNothing);
    });

    testWidgets('다른 기기에서 지운 계정이면 켤 때 서버에 맞춰 로그인 줄로 돌아온다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(), // 서버는 로그인 안 함
        login: FakeLogin(available: [LoginProvider.google]),
        extraPrefs: {AccountNotifier.cacheKey: 'google'},
      );
      await app.pump(tester, location: Routes.my);
      expect(find.byKey(const ValueKey('my.login')), findsOneWidget);
      expect(find.text(en.myAccountGoogle), findsNothing);
    });
  });

  group('로그인', () {
    testWidgets('Google: 시트 → 토큰을 서버에 → 계정 줄로 바뀌고 결제 사용자도 계정으로 묶인다', (tester) async {
      final api = FakeAiApi(balance: 4);
      final app = TestApp(
        aiApi: api,
        login: FakeLogin(available: [LoginProvider.google]),
      );
      await app.pump(tester, location: Routes.my);
      expect(find.text(en.myLoginTitle), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      expect(find.text(en.loginSheetBody), findsOneWidget);
      expect(find.byKey(const ValueKey('login.apple')), findsNothing, reason: '안드로이드는 Apple 없음');
      await _tap(tester, find.byKey(const ValueKey('login.google')));
      expect(api.logins, [('google', 'google-token')]);
      expect(find.text(en.loginDoneToast), findsOneWidget);
      expect(find.text(en.loginSheetBody), findsNothing, reason: '시트가 닫힘');
      expect(find.byKey(const ValueKey('my.account')), findsOneWidget);
      expect(find.text(en.myAccountGoogle), findsOneWidget);
      expect(app.billing.identified, ['acct-1']);
      expect(
        app.container.read(sharedPreferencesProvider).getString(AccountNotifier.cacheKey),
        'google',
      );
    });

    testWidgets('Apple: 1회용 코드를 서버에 보낸다 (iOS 는 두 방식 다 보임)', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(
        aiApi: api,
        login: FakeLogin(available: [LoginProvider.apple, LoginProvider.google]),
      );
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      expect(find.byKey(const ValueKey('login.google')), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('login.apple')));
      expect(api.logins, [('apple', 'apple-code')]);
      expect(find.text(en.myAccountApple), findsOneWidget);
    });

    testWidgets('창을 닫으면 아무것도 안 하고 시트도 그대로', (tester) async {
      final api = FakeAiApi();
      final app = TestApp(
        aiApi: api,
        login: FakeLogin(available: [LoginProvider.google], results: {LoginProvider.google: null}),
      );
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      await _tap(tester, find.byKey(const ValueKey('login.google')));
      expect(api.logins, isEmpty);
      expect(find.text(en.loginSheetBody), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(app.billing.identified, isEmpty);
    });

    for (final (why, login, error, toast) in [
      ('OS 창 오류', {LoginProvider.google: 'fail'}, null, en.loginFailedToast),
      ('서버가 토큰 거절', null, const AiApiException('bad_login', 401), en.loginFailedToast),
      (
        '서버에 로그인 설정 없음',
        null,
        const AiApiException('login_unavailable', 503),
        en.loginUnavailableToast,
      ),
    ]) {
      testWidgets('실패 ($why): 알려 주고 로그인 안 한 채로', (tester) async {
        final api = FakeAiApi()..loginError = error;
        final app = TestApp(
          aiApi: api,
          login: FakeLogin(available: [LoginProvider.google], results: login),
        );
        await app.pump(tester, location: Routes.my);
        await _tap(tester, find.byKey(const ValueKey('my.login')));
        await _tap(tester, find.byKey(const ValueKey('login.google')));
        expect(find.text(toast), findsOneWidget);
        expect(app.container.read(accountProvider).signedIn, isFalse);
        expect(app.billing.identified, isEmpty);
      });
    }
  });

  group('계정 화면', () {
    testWidgets('로그인 방식을 보여 주고, 로그아웃은 확인 뒤 이 기기만 끊는다', (tester) async {
      final api = FakeAiApi();
      final app = await _signedIn(tester, api: api);
      await _tap(tester, find.byKey(const ValueKey('my.account')));
      expect(app.router.state.matchedLocation, Routes.account);
      expect(find.text(en.myAccountApple), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('account.logout')));
      expect(find.text(en.accountLogoutSheetBody), findsOneWidget);
      expect(api.logouts, 0, reason: '확인 전엔 안 함');
      await _tap(tester, find.text(en.commonCancel));
      expect(api.logouts, 0, reason: '취소하면 그대로');
      expect(app.container.read(accountProvider).signedIn, isTrue);
      await _tap(tester, find.byKey(const ValueKey('account.logout')));
      await _tap(tester, find.text(en.accountLogoutButton).last);
      expect(api.logouts, 1);
      expect(app.billing.resets, 1);
      expect(app.login.signOuts, 1);
      expect(app.router.state.matchedLocation, Routes.my);
      expect(find.text(en.accountLogoutDoneToast), findsOneWidget);
      expect(find.byKey(const ValueKey('my.login')), findsOneWidget);
      expect(
        app.container.read(sharedPreferencesProvider).getString(AccountNotifier.cacheKey),
        isNull,
      );
    });

    testWidgets('계정 삭제: 확인 → 서버가 지우면 나 탭으로, 로그인 줄로 돌아온다', (tester) async {
      final api = FakeAiApi();
      final app = await _signedIn(tester, api: api, provider: 'google');
      await _tap(tester, find.byKey(const ValueKey('my.account')));
      await _tap(tester, find.byKey(const ValueKey('account.delete')));
      expect(app.router.state.matchedLocation, Routes.deleteAccount);
      expect(find.text(en.accountDeleteWarnTitle), findsOneWidget);
      expect(find.text(en.accountDeleteGoneCredits(10)), findsOneWidget, reason: '남은 크레딧 수를 보여 줌');
      expect(find.text(en.accountDeleteKeptDevice), findsOneWidget);
      // 확인 체크 전엔 버튼이 꺼져 있다
      await _tap(tester, find.byKey(const ValueKey('account.delete.confirm')));
      expect(find.text(en.accountDeleteSheetTitle), findsNothing);
      expect(api.deletes, 0);
      await _tap(tester, find.byKey(const ValueKey('account.delete.ack')));
      await _tap(tester, find.byKey(const ValueKey('account.delete.confirm')));
      expect(find.text(en.accountDeleteSheetBody), findsOneWidget);
      // 마지막 확인에서 취소하면 그대로
      await _tap(tester, find.text(en.commonCancel));
      expect(api.deletes, 0);
      await _tap(tester, find.byKey(const ValueKey('account.delete.confirm')));
      await _tap(tester, find.text(en.accountDeleteConfirm).last);
      expect(api.deletes, 1);
      expect(app.billing.resets, 1);
      expect(app.router.state.matchedLocation, Routes.my);
      expect(find.text(en.accountDeleteDone), findsOneWidget);
      expect(find.byKey(const ValueKey('my.login')), findsOneWidget);
    });

    testWidgets('계정 삭제가 서버에서 실패하면 그대로 두고 다시 할 수 있다', (tester) async {
      final api = FakeAiApi()..deleteError = const AiApiException('network');
      final app = await _signedIn(tester, api: api);
      unawaited(app.router.push(Routes.deleteAccount));
      await tester.pumpAndSettle();
      await _tap(tester, find.byKey(const ValueKey('account.delete.ack')));
      await _tap(tester, find.byKey(const ValueKey('account.delete.confirm')));
      await _tap(tester, find.text(en.accountDeleteConfirm).last);
      expect(find.text(en.accountDeleteFailedToast), findsOneWidget);
      expect(find.text(en.accountDeleteDone), findsNothing);
      expect(app.router.state.matchedLocation, Routes.deleteAccount);
      expect(app.container.read(accountProvider).signedIn, isTrue);
      expect(app.billing.resets, 0, reason: '못 지웠으면 결제 묶음도 그대로');
    });

    testWidgets('설정 화면엔 계정 삭제 줄이 없다 (계정 화면 한 곳에서만)', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi()..provider = 'apple',
        login: FakeLogin(available: [LoginProvider.apple]),
      );
      await app.pump(tester, location: Routes.settings);
      expect(find.text(en.accountDeleteTitle), findsNothing);
    });
  });
}
