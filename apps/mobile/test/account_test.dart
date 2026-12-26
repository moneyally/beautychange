// 계정 (ADR 0026·0027): 나 탭 계정 줄 · 로그인 시트(카카오·Apple·Google·이메일) · 이메일 가입/로그인/비밀번호 찾기 ·
// 계정 화면 · 로그아웃 · 계정 삭제.
import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:edit_core/edit_core.dart';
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
    testWidgets('회사 로그인이 하나도 없어도 서버가 있으면 줄이 있고, 시트엔 이메일만', (tester) async {
      final app = TestApp(aiApi: FakeAiApi());
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      expect(find.byKey(const ValueKey('login.email')), findsOneWidget);
      expect(find.byKey(const ValueKey('login.kakao')), findsNothing);
      expect(find.byKey(const ValueKey('login.google')), findsNothing);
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
      expect(app.login.disconnects, 1, reason: '회사 쪽 연결(Google·카카오)도 끊는다');
      expect(app.login.unlinked, {LoginProvider.google});
      expect(app.login.signOuts, 0);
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

  group('카카오', () {
    testWidgets('시트 맨 위에 카카오, 누르면 ID 토큰을 서버에 → 카카오 계정', (tester) async {
      final api = FakeAiApi();
      final login = FakeLogin(
        available: [LoginProvider.apple, LoginProvider.google, LoginProvider.kakao],
      );
      final app = TestApp(aiApi: api, login: login);
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      final kakaoY = tester.getTopLeft(find.byKey(const ValueKey('login.kakao'))).dy;
      expect(kakaoY, lessThan(tester.getTopLeft(find.byKey(const ValueKey('login.google'))).dy));
      expect(find.text(en.loginKakaoLabel), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('login.kakao')));
      expect(login.asked, [LoginProvider.kakao]);
      expect(api.logins, [('kakao', 'kakao-token')]);
      expect(find.text(en.myAccountKakao), findsOneWidget);
      expect(app.billing.identified, ['acct-1']);
    });
  });

  group('이메일', () {
    Future<(TestApp, FakeAiApi)> openEmail(WidgetTester tester, {FakeAiApi? api}) async {
      final ai = api ?? FakeAiApi(balance: 3);
      final app = TestApp(aiApi: ai);
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      await _tap(tester, find.byKey(const ValueKey('login.email')));
      expect(app.router.state.matchedLocation, Routes.emailLogin);
      return (app, ai);
    }

    Future<void> fill(WidgetTester tester, String email, String password) async {
      await tester.enterText(find.byKey(const ValueKey('email.address')), email);
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('email.password')),
          matching: find.byType(EditableText),
        ),
        password,
      );
    }

    testWidgets('가입: 비밀번호는 가려져 있고, 가입하면 나 탭에 이메일 계정 (크레딧 그대로)', (tester) async {
      final (app, api) = await openEmail(tester);
      await _tap(tester, find.text(en.emailModeSignUp));
      expect(find.text(en.emailSignUpBody), findsOneWidget);
      await fill(tester, 'Yuna@Naver.com', 'blue-sky-2026');
      final field = tester.widget<EditableText>(
        find.descendant(
          of: find.byKey(const ValueKey('email.password')),
          matching: find.byType(EditableText),
        ),
      );
      expect(field.obscureText, isTrue);
      await _tap(tester, find.byTooltip(en.passwordShowTooltip));
      expect(
        tester
            .widget<EditableText>(
              find.descendant(
                of: find.byKey(const ValueKey('email.password')),
                matching: find.byType(EditableText),
              ),
            )
            .obscureText,
        isFalse,
      );
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(api.passwords, {'yuna@naver.com': 'blue-sky-2026'});
      expect(app.router.state.matchedLocation, Routes.my);
      expect(find.text(en.loginDoneToast), findsOneWidget);
      expect(find.text(en.myAccountEmail), findsOneWidget);
      expect(app.billing.identified, ['acct-1']);
      // 계정 화면: 이메일을 받은 계정에 '이메일은 받지 않아요' 라고 하지 않는다.
      await _tap(tester, find.byKey(const ValueKey('my.account')));
      expect(find.text(en.accountPrivacyNoteEmail), findsOneWidget);
      expect(find.text(en.accountPrivacyNote), findsNothing);
    });

    testWidgets('가입: 짧은 비밀번호·이상한 이메일은 서버에 보내기 전에 막는다', (tester) async {
      final (_, api) = await openEmail(tester);
      await _tap(tester, find.text(en.emailModeSignUp));
      await fill(tester, 'not-an-email', 'blue-sky-2026');
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(find.text(en.emailErrorBadEmail), findsOneWidget);
      await fill(tester, 'a@b.com', 'short');
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(find.text(en.emailErrorShort), findsOneWidget);
      expect(api.signupCalls, 0, reason: '서버에 보내기 전에 막는다');
    });

    testWidgets('가입: 이미 있는 이메일이면 알려 주고, 로그인으로 들어오면 된다', (tester) async {
      final api = FakeAiApi()..passwords['a@b.com'] = 'blue-sky-2026';
      final (app, _) = await openEmail(tester, api: api);
      await _tap(tester, find.text(en.emailModeSignUp));
      await fill(tester, 'a@b.com', 'other-sky-2026');
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(find.text(en.emailErrorTaken), findsOneWidget);
      expect(app.router.state.matchedLocation, Routes.emailLogin);
      await _tap(tester, find.text(en.emailModeSignIn));
      expect(find.text(en.emailErrorTaken), findsNothing, reason: '고르기를 바꾸면 오류를 지운다');
      await fill(tester, 'a@b.com', 'wrong-pass-1');
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(find.text(en.emailErrorBadLogin), findsOneWidget);
      await fill(tester, 'a@b.com', 'blue-sky-2026');
      await _tap(tester, find.byKey(const ValueKey('email.submit')));
      expect(find.text(en.myAccountEmail), findsOneWidget);
    });

    testWidgets('서버가 메일을 안 켰으면 비밀번호 찾기 버튼이 없다', (tester) async {
      await openEmail(tester, api: FakeAiApi()..passwordReset = false);
      expect(find.byKey(const ValueKey('email.forgot')), findsNothing);
    });

    testWidgets('비밀번호 찾기: 적어 둔 이메일로 번호 → 틀린 번호는 알려 주고 → 맞으면 바뀌고 로그인', (tester) async {
      final api = FakeAiApi()..passwords['a@b.com'] = 'old-sky-2026';
      final (app, _) = await openEmail(tester, api: api);
      await tester.enterText(find.byKey(const ValueKey('email.address')), 'a@b.com');
      await _tap(tester, find.byKey(const ValueKey('email.forgot')));
      expect(app.router.state.matchedLocation, Routes.passwordReset);
      expect(find.text(en.resetBody), findsOneWidget);
      await _tap(tester, find.byKey(const ValueKey('reset.submit')));
      expect(api.resetStarts, ['a@b.com']);
      expect(find.text(en.resetSentBody('a@b.com')), findsOneWidget);
      expect(find.text(en.resetOtherDevicesNote), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('reset.code')), '999999');
      await tester.enterText(
        find.descendant(
          of: find.byKey(const ValueKey('reset.password')),
          matching: find.byType(EditableText),
        ),
        'new-sky-2027',
      );
      await _tap(tester, find.byKey(const ValueKey('reset.submit')));
      expect(find.text(en.resetErrorBadCode), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('reset.code')), '123456');
      await _tap(tester, find.byKey(const ValueKey('reset.submit')));
      expect(api.passwords['a@b.com'], 'new-sky-2027');
      expect(app.router.state.matchedLocation, Routes.my);
      expect(find.text(en.resetDoneToast), findsOneWidget);
      expect(find.text(en.myAccountEmail), findsOneWidget);
    });

    testWidgets('가입하지 않은 이메일도 똑같이 보냈다고 한다 (가입 여부를 알리지 않음)', (tester) async {
      final (app, api) = await openEmail(tester);
      unawaited(app.router.push(Routes.passwordReset));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('reset.email')), 'ghost@b.com');
      await _tap(tester, find.byKey(const ValueKey('reset.submit')));
      expect(find.text(en.resetSentBody('ghost@b.com')), findsOneWidget);
      expect(api.resetCodes, isEmpty);
    });
  });

  group('PRO 는 계정을 따라간다', () {
    testWidgets('PRO 를 산 계정으로 로그인하면 바로 켜지고, 로그아웃하면 바로 꺼진다', (tester) async {
      final app = TestApp(
        aiApi: FakeAiApi(),
        login: FakeLogin(available: [LoginProvider.google]),
      );
      app.billing.accounts['acct-1'] = const Entitlements(isPro: true);
      await app.pump(tester, location: Routes.my);
      await _tap(tester, find.byKey(const ValueKey('my.login')));
      await _tap(tester, find.byKey(const ValueKey('login.google')));
      expect(app.container.read(entitlementsProvider).isPro, isTrue);
      await app.container.read(accountProvider.notifier).signOut();
      await tester.pumpAndSettle();
      expect(app.container.read(entitlementsProvider).isPro, isFalse);
    });
  });

  group('Google 연결 끊기 (계정 삭제)', () {
    test('앱을 껐다 켰어도 준비하고 지난 로그인을 되살린 뒤 끊는다', () async {
      final g = _FakeGoogle();
      await PlatformLoginProviders(session: g).disconnect({LoginProvider.google});
      expect(g.calls.take(3), ['initialize', 'restore', 'disconnect']);
    });

    test('Google 을 안 쓴 계정이면 건드리지 않는다 (계정 고르는 창이 뜨지 않게)', () async {
      final g = _FakeGoogle();
      await PlatformLoginProviders(session: g).disconnect({LoginProvider.kakao});
      expect(g.calls, isEmpty);
    });
  });
}

class _FakeGoogle extends GoogleSession {
  final calls = <String>[];

  @override
  Future<void> initialize() async => calls.add('initialize');

  @override
  Future<Object?> restore() async {
    calls.add('restore');
    return null;
  }

  @override
  Future<void> disconnect() async => calls.add('disconnect');

  @override
  Future<void> signOut() async => calls.add('signOut');
}
