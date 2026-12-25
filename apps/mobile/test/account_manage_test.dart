// 계정 돌보기 (ADR 0058): 로그인 방법 더하기·빼기 · 로그인한 기기 · 비밀번호 바꾸기 · 멈춘 템플릿.
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fake_ai_api.dart';
import 'support/test_app.dart';

Future<void> _tap(WidgetTester tester, String key) async {
  final f = find.byKey(ValueKey(key));
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

bool _has(String key) => find.byKey(ValueKey(key)).evaluate().isNotEmpty;

Future<TestApp> _open(WidgetTester tester, FakeAiApi api, {String provider = 'password'}) async {
  api.provider = provider;
  final app = TestApp(
    aiApi: api,
    login: FakeLogin(available: const [LoginProvider.apple, LoginProvider.google]),
    extraPrefs: {AccountNotifier.cacheKey: provider},
  );
  await app.pump(tester, location: Routes.account);
  await tester.pumpAndSettle();
  return app;
}

AccountDevice _device(String id, String? platform) =>
    (id: id, platform: platform, lastSeen: DateTime.utc(2026, 12, 20), current: false);

void main() {
  testWidgets('이메일 계정: 가린 이메일이 보이고 하나뿐이면 빼기가 없다', (tester) async {
    await _open(tester, FakeAiApi());
    expect(find.text('so***@naver.com'), findsOneWidget);
    expect(_has('account.unlink.email'), isFalse);
    expect(_has('account.link.google'), isTrue);
    expect(_has('account.link.apple'), isTrue);
  });

  testWidgets('더하기 → 두 개가 되면 뺄 수 있고, 보이던 것을 빼면 나 탭도 남은 것으로', (tester) async {
    final api = FakeAiApi();
    final app = await _open(tester, api);
    await _tap(tester, 'account.link.google');
    expect(api.logins, [('+google', 'google-token')]);
    expect(find.text(en.accountLinkedToast), findsOneWidget);
    expect(app.container.read(accountProvider).provider, LoginProvider.email);
    expect(_has('account.link.google'), isFalse);

    await _tap(tester, 'account.unlink.email');
    expect(api.provider, 'password', reason: '확인 전엔 안 뺀다');
    await tester.tap(find.text(en.accountUnlinkButton).last);
    await tester.pumpAndSettle();
    expect(app.container.read(accountProvider).provider, LoginProvider.google);
    expect(app.container.read(accountProvider).busy, isFalse);
    expect(_has('account.password'), isFalse, reason: '이메일 로그인이 없으면 바꿀 비밀번호도 없다');
  });

  for (final (code, toast) in [
    ('login_taken', en.accountLinkTaken),
    ('network', en.accountManageFailed),
  ]) {
    testWidgets('더하기가 안 되면($code) 이유를 알린다', (tester) async {
      final api = FakeAiApi();
      final app = await _open(tester, api);
      api.manageError = AiApiException(code, 409);
      await _tap(tester, 'account.link.google');
      expect(find.text(toast), findsOneWidget);
      expect(app.container.read(accountProvider).provider, LoginProvider.email);
    });
  }

  testWidgets('기기: 이 기기는 로그아웃 단추가 없고, 하나씩 또는 한 번에 끊는다', (tester) async {
    final api = FakeAiApi();
    api.accountDevices = [
      ...api.accountDevices,
      _device('d-2', 'android'),
      _device('d-3', null),
      _device('d-4', 'ios'),
    ];
    await _open(tester, api);
    expect(_has('account.device.out.d-1'), isFalse);
    expect(find.text(en.accountDeviceThis), findsOneWidget);
    await _tap(tester, 'account.device.out.d-2');
    await tester.tap(find.text(en.commonCancel));
    await tester.pumpAndSettle();
    expect(api.accountDevices, hasLength(4), reason: '취소하면 그대로');
    await _tap(tester, 'account.device.out.d-2');
    await tester.tap(find.text(en.accountLogoutButton).last);
    await tester.pumpAndSettle();
    expect(_has('account.device.d-2'), isFalse);
    await _tap(tester, 'account.device.others');
    await tester.tap(find.text(en.accountLogoutButton).last);
    await tester.pumpAndSettle();
    expect(api.accountDevices.map((d) => d.id), ['d-1']);
    expect(_has('account.device.others'), isFalse);
  });

  testWidgets('서버에 못 닿으면 계정 이름은 보이고 다시 시도할 수 있다', (tester) async {
    final api = FakeAiApi()..manageError = const AiApiException('network');
    await _open(tester, api);
    expect(find.text(en.myAccountEmail), findsOneWidget);
    api.manageError = null;
    await _tap(tester, 'account.retry');
    expect(_has('account.device.d-1'), isTrue);
  });

  testWidgets('다른 기기에서 이 기기를 끊었으면 로그인 안 한 상태로 맞춘다', (tester) async {
    final api = _KickedApi();
    final app = await _open(tester, api);
    await tester.pumpAndSettle();
    expect(app.container.read(accountProvider).signedIn, isFalse);
    expect(app.router.state.matchedLocation, Routes.my);
    expect(app.billing.resets, 1, reason: '결제 사용자도 그 계정에서 뗀다');
  });

  group('비밀번호 바꾸기', () {
    Future<void> fill(WidgetTester tester, String current, String next) async {
      await tester.enterText(find.byKey(const ValueKey('password.current')), current);
      await tester.enterText(find.byKey(const ValueKey('password.next')), next);
      await _tap(tester, 'password.submit');
    }

    testWidgets('짧거나 같으면 서버에 안 보내고, 맞으면 바꾸고 돌아온다', (tester) async {
      final api = FakeAiApi();
      final app = await _open(tester, api);
      await _tap(tester, 'account.password');
      await fill(tester, '', 'green-sea-2026');
      expect(find.text(en.passwordErrorCurrent), findsOneWidget);
      await fill(tester, 'blue-sky-2026', 'short');
      expect(find.text(en.emailErrorShort), findsOneWidget);
      await fill(tester, 'blue-sky-2026', 'blue-sky-2026');
      expect(find.text(en.passwordErrorSame), findsOneWidget);
      expect(api.passwordChanges, isEmpty);
      await fill(tester, 'blue-sky-2026', 'green-sea-2026');
      expect(api.passwordChanges, [('blue-sky-2026', 'green-sea-2026')]);
      expect(find.text(en.resetDoneToast), findsOneWidget);
      expect(app.router.state.matchedLocation, Routes.account);
    });

    for (final (code, text) in [
      ('bad_login', en.passwordErrorCurrent),
      ('too_many_attempts', en.emailErrorTooMany),
      ('password_too_common', en.emailErrorCommon),
      ('network', en.accountManageFailed),
    ]) {
      testWidgets('안 되면($code) 이유가 보이고 화면에 남는다', (tester) async {
        final api = FakeAiApi();
        await _open(tester, api);
        await _tap(tester, 'account.password');
        api.manageError = AiApiException(code, 400);
        await fill(tester, 'blue-sky-2026', 'green-sea-2026');
        expect(find.text(text), findsOneWidget);
        expect(_has('password.submit'), isTrue);
      });
    }
  });

  testWidgets('신고가 쌓여 멈춘 템플릿은 목록에서 빠진다', (tester) async {
    final app = TestApp(aiApi: FakeAiApi()..paused = {'studio_profile'});
    await app.pump(tester);
    await tester.pumpAndSettle();
    final ids = app.container.read(aiTemplatesProvider).map((t) => t.id);
    expect(ids, isNot(contains('studio_profile')));
    expect(ids, contains('film_couple'));
  });

  test('멈춘 템플릿으로 만들면 다른 것으로 하라고 알린다', () {
    expect(aiProblemOf(const AiApiException('template_paused', 409)), AiProblem.paused);
  });
}

/// 다른 기기에서 끊긴 기기: 토큰이 더는 안 통한다.
class _KickedApi extends FakeAiApi {
  @override
  Future<AiMe> me() async => throw const AiApiException('unauthorized', 401);

  @override
  Future<AccountInfo> account() async => throw const AiApiException('unauthorized', 401);
}
