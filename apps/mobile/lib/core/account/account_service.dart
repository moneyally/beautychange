import 'dart:async';
import 'dart:io' show Platform;

import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:kakao_flutter_sdk_user/kakao_flutter_sdk_user.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// 로그인 방식 (ADR 0026·0027). [wire] = 서버 응답의 이름.
enum LoginProvider {
  apple('apple'),
  google('google'),
  kakao('kakao'),

  /// 이메일+비밀번호 (OS 로그인 창이 아니라 앱 화면).
  email('password');

  new(this.wire);

  final String wire;

  static LoginProvider? fromWire(String? v) => values.where((p) => p.wire == v).firstOrNull;
}

/// OS 의 로그인 창. 시험에서는 가짜로 바꿔 낀다.
abstract interface class LoginProviders {
  /// 이 기기에서 보여 줄 회사 로그인 (설정·OS 가 안 되면 빠진다). Apple 은 iOS 만 (안드로이드는 규정상 필수 아님, ADR 0026).
  /// 이메일은 여기 없다 — 서버만 있으면 늘 된다.
  List<LoginProvider> get available;

  /// Google·카카오 = ID 토큰, Apple = 1회용 인가 코드. 사용자가 창을 닫으면 null, 그 밖의 실패는 [LoginFailed].
  Future<String?> credential(LoginProvider provider);

  /// 로그아웃 뒤 다음 로그인에서 계정을 다시 고르게 한다 (기기에 남은 Google·카카오 세션 정리).
  Future<void> signOut();

  /// 계정을 지울 때: 회사 쪽 연결(동의)까지 끊는다 (Google disconnect·카카오 unlink). Apple 은 서버가 끊는다.
  /// [linked] = 지운 계정에 붙어 있던 로그인 방법.
  Future<void> disconnect(Set<LoginProvider> linked);
}

class LoginFailed implements Exception {
  const new(this.reason);

  final String reason;

  @override
  String toString() => 'LoginFailed($reason)';
}

/// google_sign_in 7.2 에서 연결을 끊을 때 쓰는 것만. 시험은 가짜로 바꿔 낀다.
class GoogleSession {
  const new();

  Future<void> initialize() => GoogleSignIn.instance.initialize(
    clientId: !kIsWeb && Platform.isIOS ? LoginConfig.googleIosClientId : null,
    serverClientId: LoginConfig.googleServerClientId,
  );

  /// 지난번 로그인을 되살린다. 못 되살리면 null.
  Future<Object?> restore() async => await GoogleSignIn.instance.attemptLightweightAuthentication();
  Future<void> disconnect() => GoogleSignIn.instance.disconnect();
  Future<void> signOut() => GoogleSignIn.instance.signOut();
}

/// 실제 OS 로그인 창 (google_sign_in 7.2, sign_in_with_apple 8.2).
class PlatformLoginProviders implements LoginProviders {
  new({this._session = const GoogleSession()});

  final GoogleSession _session;
  Future<void>? _googleReady;

  /// 이번 실행에서 Google 로 로그인했나 (아니면 끊기 전에 되살려야 한다).
  bool _googleSignedIn = false;
  Future<void>? _kakaoReady;

  static bool get _ios => !kIsWeb && Platform.isIOS;
  static bool get _android => !kIsWeb && Platform.isAndroid;

  @override
  List<LoginProvider> get available => [
    // 애플 규정 4.8: 다른 회사 로그인을 주면 같은 수준의 로그인도 함께 (iOS).
    if (_ios) LoginProvider.apple,
    if (LoginConfig.kakaoNativeAppKey.isNotEmpty && (_ios || _android)) LoginProvider.kakao,
    if (LoginConfig.googleServerClientId.isNotEmpty &&
        (_android || (_ios && LoginConfig.googleIosClientId.isNotEmpty)))
      LoginProvider.google,
  ];

  Future<void> _kakao() =>
      _kakaoReady ??= KakaoSdk.init(nativeAppKey: LoginConfig.kakaoNativeAppKey);

  /// 사용자가 카카오 창을 닫음 (카카오 문서: PlatformException CANCELED, 동의 화면 취소 = access_denied).
  static bool _kakaoCancelled(Object e) =>
      (e is PlatformException && e.code == 'CANCELED') ||
      (e is KakaoClientException && e.reason == ClientErrorCause.cancelled) ||
      (e is KakaoAuthException && e.error == AuthErrorCause.accessDenied);

  /// 카카오톡이 있으면 카카오톡으로, 실패하면(취소 말고) 카카오계정 웹 로그인으로 (카카오 문서 권장 흐름).
  Future<String?> _kakaoIdToken() async {
    await _kakao();
    try {
      OAuthToken token;
      if (await isKakaoTalkInstalled()) {
        try {
          token = await UserApi.instance.loginWithKakaoTalk();
        } on Object catch (e) {
          if (_kakaoCancelled(e)) return null;
          token = await UserApi.instance.loginWithKakaoAccount();
        }
      } else {
        token = await UserApi.instance.loginWithKakaoAccount();
      }
      final id = token.idToken;
      // OpenID Connect 를 안 켠 앱이면 ID 토큰이 없다 (카카오디벨로퍼스 설정).
      if (id == null || id.isEmpty) throw const LoginFailed('no_id_token');
      return id;
    } on LoginFailed {
      rethrow;
    } on Object catch (e) {
      if (_kakaoCancelled(e)) return null;
      throw LoginFailed('kakao:$e');
    }
  }

  /// google_sign_in 7: initialize 는 한 번만, 다른 호출보다 먼저.
  Future<void> _google() => _googleReady ??= _session.initialize();

  @override
  Future<String?> credential(LoginProvider provider) async {
    switch (provider) {
      case LoginProvider.google:
        try {
          await _google();
          if (!GoogleSignIn.instance.supportsAuthenticate()) {
            throw const LoginFailed('unsupported');
          }
          final account = await GoogleSignIn.instance.authenticate();
          _googleSignedIn = true;
          final token = account.authentication.idToken;
          if (token == null || token.isEmpty) throw const LoginFailed('no_token');
          return token;
        } on GoogleSignInException catch (e) {
          return switch (e.code) {
            GoogleSignInExceptionCode.canceled || GoogleSignInExceptionCode.interrupted => null,
            _ => throw LoginFailed(e.code.name),
          };
        }
      case LoginProvider.apple:
        try {
          // 이메일·이름은 받지 않는다 (개인정보 처리방침 — 받는 건 Apple 식별값뿐).
          final c = await SignInWithApple.getAppleIDCredential(scopes: const []);
          return c.authorizationCode;
        } on SignInWithAppleAuthorizationException catch (e) {
          if (e.code == AuthorizationErrorCode.canceled) return null;
          throw LoginFailed(e.code.name);
        } on SignInWithAppleException catch (e) {
          throw LoginFailed('$e');
        }
      case LoginProvider.kakao:
        return await _kakaoIdToken();
      case LoginProvider.email:
        throw ArgumentError('이메일 로그인은 OS 로그인 창이 없어요');
    }
  }

  @override
  Future<void> signOut() async {
    // 기기 세션만 정리하는 것이라 실패해도 로그아웃은 된다.
    if (_googleReady != null) {
      try {
        await _session.signOut();
      } on Object {
        // 위와 같음
      }
    }
    if (_kakaoReady != null) {
      try {
        await UserApi.instance.logout();
      } on Object {
        // 위와 같음
      }
    }
  }

  @override
  Future<void> disconnect(Set<LoginProvider> linked) async {
    if (_googleSignedIn || linked.contains(LoginProvider.google)) {
      try {
        await _google();
        // 끊기는 플러그인이 이번 실행에서 아는 계정만 끊는다 (google_sign_in_android 7.2 `_cachedAccounts`,
        // iOS currentUser). 앱을 껐다 켰으면 지난 로그인부터 되살린다.
        if (!_googleSignedIn) await _session.restore();
        await _session.disconnect();
        _googleSignedIn = false;
      } on Object {
        // 이미 끊겼거나 오프라인 — 계정 삭제는 서버가 이미 끝냈다.
      }
    }
    if (LoginConfig.kakaoNativeAppKey.isNotEmpty) {
      try {
        await _kakao();
        await UserApi.instance.unlink();
      } on Object {
        // 위와 같음
      }
    }
    await signOut();
  }
}

final loginProvidersProvider = Provider<LoginProviders>((ref) => PlatformLoginProviders());

enum AccountResult { done, cancelled, failed, unavailable }

/// 지금 로그인 상태. 원본은 서버(GET /v1/me)이고, 기기에는 화면을 바로 그리려고 마지막 값을 기억한다.
@immutable
class AccountState {
  const new({this.provider, this.busy = false});

  final LoginProvider? provider;

  /// 로그인·로그아웃·삭제 중 (버튼을 두 번 못 누르게).
  final bool busy;

  bool get signedIn => provider != null;
}

class AccountNotifier extends Notifier<AccountState> {
  static const cacheKey = 'account.provider.v1';

  AiApi? get _api => ref.read(aiApiProvider);

  @override
  AccountState build() {
    final api = ref.watch(aiApiProvider);
    if (api == null) return const AccountState();
    final cached = LoginProvider.fromWire(ref.read(sharedPreferencesProvider).getString(cacheKey));
    // 다른 기기에서 계정을 지웠을 수도 있어서 켤 때 한 번 서버에 맞춘다.
    unawaited(Future.microtask(refresh));
    return AccountState(provider: cached);
  }

  Future<void> _remember(LoginProvider? p) async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (p == null) {
      await prefs.remove(cacheKey);
    } else {
      await prefs.setString(cacheKey, p.wire);
    }
  }

  /// 서버 상태로 맞춘다. 못 닿으면 기억한 값을 그대로 둔다.
  /// 동시에 여러 번 불러도 한 번만 묻는다.
  Future<void> refresh() => _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  Future<void>? _refreshing;

  Future<void> _refresh() async {
    final api = _api;
    if (api == null || state.busy) return;
    try {
      final birthYear = ref.read(appSettingsProvider).birthYear;
      await api.ensureDevice(birthYear: birthYear);
      final AiMe me;
      try {
        me = await api.me();
      } on AiApiException catch (e) {
        // 다른 기기에서 이 기기를 로그아웃시켰다 (비밀번호 바꾸기·기기 목록) → 로그인 안 한 채로 다시 시작.
        if (e.code != 'unauthorized') rethrow;
        await _afterLeave();
        if (ref.mounted) state = const AccountState();
        return;
      }
      if (!ref.mounted || state.busy) return;
      final p = LoginProvider.fromWire(me.provider);
      await _remember(p);
      if (ref.mounted) state = AccountState(provider: p);
    } on Object {
      // 오프라인 — 다음에 다시.
    }
  }

  Future<AccountResult> signIn(LoginProvider provider) async {
    final api = _api;
    if (api == null) return AccountResult.unavailable;
    if (state.busy) return AccountResult.cancelled;
    final login = ref.read(loginProvidersProvider);
    state = AccountState(provider: state.provider, busy: true);
    try {
      final credential = await login.credential(provider);
      if (credential == null) return AccountResult.cancelled;
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      final me = switch (provider) {
        LoginProvider.google => await api.loginGoogle(credential),
        LoginProvider.apple => await api.loginApple(credential),
        LoginProvider.kakao => await api.loginKakao(credential),
        LoginProvider.email => throw ArgumentError('이메일은 signInWithEmail'),
      };
      await _signedIn(me, provider);
      return AccountResult.done;
    } on LoginFailed {
      return AccountResult.failed;
    } on AiApiException catch (e) {
      return e.code == 'login_unavailable' ? AccountResult.unavailable : AccountResult.failed;
    } finally {
      if (ref.mounted) {
        if (state.busy) state = AccountState(provider: state.provider);
        ref.invalidate(aiCreditsProvider);
      }
    }
  }

  Future<void> _signedIn(AiMe me, LoginProvider fallback) async {
    final p = LoginProvider.fromWire(me.provider) ?? fallback;
    await _remember(p);
    // 결제도 이 계정으로 (크레딧·PRO 가 계정을 따라오게, ADR 0025). 못 묶어도 로그인은 된다 — 사기 전에 다시 묶는다.
    if (await ref.read(billingServiceProvider).identify(me.userId)) {
      await ref.read(entitlementsProvider.notifier).reload();
    }
    if (ref.mounted) state = AccountState(provider: p);
  }

  /// 이메일 화면 공통: 바쁨 표시 → 서버 → 로그인 처리. 성공이면 null, 아니면 서버 오류 코드
  /// (email_taken·bad_login·too_many_attempts·password_too_short·password_too_common·bad_email·
  /// minor_restricted·bad_code·code_expired·login_unavailable·network …).
  Future<String?> _email(Future<AiMe?> Function(AiApi api) call) async {
    final api = _api;
    if (api == null) return 'login_unavailable';
    if (state.busy) return 'busy';
    state = AccountState(provider: state.provider, busy: true);
    try {
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      final me = await call(api);
      if (me != null) await _signedIn(me, LoginProvider.email);
      return null;
    } on AiApiException catch (e) {
      return e.code;
    } finally {
      if (ref.mounted) {
        if (state.busy) state = AccountState(provider: state.provider);
        ref.invalidate(aiCreditsProvider);
      }
    }
  }

  Future<String?> signUpWithEmail(String email, String password) => _email(
    (api) => api.passwordSignup(
      email: email,
      password: password,
      birthYear: ref.read(appSettingsProvider).birthYear,
    ),
  );

  Future<String?> signInWithEmail(String email, String password) =>
      _email((api) => api.passwordLogin(email: email, password: password));

  /// 비밀번호 찾기 번호 보내기 (로그인 상태는 안 바뀐다).
  Future<String?> sendResetCode(String email) => _email((api) async {
    await api.passwordResetStart(email);
    return null;
  });

  Future<String?> resetPassword(String email, String code, String newPassword) =>
      _email((api) => api.passwordResetFinish(email: email, code: code, newPassword: newPassword));

  /// 로그인한 채로 비밀번호 바꾸기 (ADR 0058). 성공이면 null, 아니면 서버 오류 코드.
  Future<String?> changePassword(String current, String next) => _manage((api) async {
    await api.passwordChange(current: current, next: next);
    ref.invalidate(accountInfoProvider);
  });

  /// 로그인 방법 더하기. 성공이면 null, 창을 닫았으면 'cancelled', 아니면 서버 오류 코드.
  Future<String?> addLogin(LoginProvider provider) => _manage((api) async {
    final credential = await ref.read(loginProvidersProvider).credential(provider);
    if (credential == null) throw const AiApiException('cancelled');
    await api.addLogin(provider.wire, credential);
    ref.invalidate(accountInfoProvider);
  });

  Future<String?> removeLogin(LoginProvider provider) => _manage((api) async {
    final info = await api.removeLogin(provider.wire);
    ref.invalidate(accountInfoProvider);
    // 보이던 방식을 뺐으면 남은 것으로.
    if (state.provider == provider) {
      final left = LoginProvider.fromWire(info.logins.firstOrNull?.provider);
      await _remember(left);
      if (ref.mounted) state = AccountState(provider: left, busy: true);
    }
  });

  /// 다른 기기 로그아웃 ([id] 가 null 이면 이 기기 말고 모두).
  Future<String?> removeDevice([String? id]) => _manage((api) async {
    await api.removeDevice(id);
    ref.invalidate(accountInfoProvider);
  });

  Future<String?> _manage(Future<void> Function(AiApi api) call) async {
    final api = _api;
    if (api == null) return 'login_unavailable';
    if (state.busy) return 'busy';
    state = AccountState(provider: state.provider, busy: true);
    try {
      await call(api);
      return null;
    } on AiApiException catch (e) {
      return e.code;
    } on LoginFailed {
      return 'login_failed';
    } finally {
      if (ref.mounted) state = AccountState(provider: state.provider);
    }
  }

  /// 이 기기만 로그아웃. 서버에 못 닿아도 기기는 로그아웃한다.
  Future<void> signOut() async {
    final api = _api;
    if (api == null || state.busy) return;
    state = AccountState(provider: state.provider, busy: true);
    try {
      await api.logout();
      await _afterLeave();
    } finally {
      if (ref.mounted) {
        state = const AccountState();
        ref.invalidate(aiCreditsProvider);
      }
    }
  }

  /// 계정 삭제. 서버가 지웠을 때만 true (실패하면 아무것도 바꾸지 않는다).
  Future<bool> deleteAccount() async {
    final api = _api;
    if (api == null || state.busy) return false;
    // 지우고 나면 물어볼 수 없으니 붙어 있던 로그인 방법을 먼저 적어 둔다.
    final linked = {
      ?state.provider,
      for (final l in ref.read(accountInfoProvider).value?.logins ?? const <AccountLogin>[])
        ?LoginProvider.fromWire(l.provider),
    };
    state = AccountState(provider: state.provider, busy: true);
    try {
      await api.deleteAccount();
    } on Object {
      if (ref.mounted) state = AccountState(provider: state.provider);
      return false;
    }
    try {
      await _afterLeave(disconnect: linked);
    } finally {
      if (ref.mounted) {
        state = const AccountState();
        ref.invalidate(aiCreditsProvider);
      }
    }
    return true;
  }

  Future<void> _afterLeave({Set<LoginProvider>? disconnect}) async {
    await _remember(null);
    await ref.read(billingServiceProvider).reset();
    await ref.read(entitlementsProvider.notifier).reload();
    final login = ref.read(loginProvidersProvider);
    await (disconnect == null ? login.signOut() : login.disconnect(disconnect));
  }
}

final accountProvider = NotifierProvider<AccountNotifier, AccountState>(AccountNotifier.new);

/// 계정 화면: 로그인 방법과 기기. 이 기기가 그사이 로그아웃됐으면 계정 상태도 맞춘다.
final FutureProvider<AccountInfo> accountInfoProvider = FutureProvider.autoDispose<AccountInfo>((
  ref,
) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) throw const AiApiException('login_unavailable');
  try {
    return await api.account();
  } on AiApiException catch (e) {
    if ((e.code == 'unauthorized' || e.code == 'not_signed_in') &&
        ref.read(accountProvider).signedIn) {
      unawaited(Future.microtask(ref.read(accountProvider.notifier).refresh));
    }
    rethrow;
  }
});

/// 서버가 켠 로그인 기능 (비밀번호 찾기 메일 등). 서버가 없거나 못 닿으면 다 끈 값.
final authOptionsProvider = FutureProvider<AuthOptions>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) return const AuthOptions();
  try {
    return await api.authOptions();
  } on Object {
    return const AuthOptions();
  }
});
