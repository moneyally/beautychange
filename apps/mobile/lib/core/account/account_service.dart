import 'dart:async';
import 'dart:io' show Platform;

import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// 로그인 방식 (ADR 0026). 서버 응답의 'apple'·'google' 과 같은 이름.
enum LoginProvider {
  apple,
  google;

  static LoginProvider? fromWire(String? v) => switch (v) {
    'apple' => apple,
    'google' => google,
    _ => null,
  };
}

/// OS 의 로그인 창. 시험에서는 가짜로 바꿔 낀다.
abstract interface class LoginProviders {
  /// 이 기기에서 보여 줄 방식 (설정·OS 가 안 되면 빠진다). Apple 은 iOS 만 (안드로이드는 규정상 필수 아님, ADR 0026).
  List<LoginProvider> get available;

  /// Google = ID 토큰, Apple = 1회용 인가 코드. 사용자가 창을 닫으면 null, 그 밖의 실패는 [LoginFailed].
  Future<String?> credential(LoginProvider provider);

  /// 로그아웃 뒤 다음 로그인에서 계정을 다시 고르게 한다 (Google 만 기기에 세션이 남음).
  Future<void> signOut();
}

class LoginFailed implements Exception {
  const new(this.reason);

  final String reason;

  @override
  String toString() => 'LoginFailed($reason)';
}

/// 실제 OS 로그인 창 (google_sign_in 7.2, sign_in_with_apple 8.2).
class PlatformLoginProviders implements LoginProviders {
  new();

  Future<void>? _googleReady;

  static bool get _ios => !kIsWeb && Platform.isIOS;
  static bool get _android => !kIsWeb && Platform.isAndroid;

  @override
  List<LoginProvider> get available => [
    // 애플 규정 4.8: 다른 회사 로그인을 주면 같은 수준의 로그인도 함께 (iOS).
    if (_ios) LoginProvider.apple,
    if (LoginConfig.googleServerClientId.isNotEmpty &&
        (_android || (_ios && LoginConfig.googleIosClientId.isNotEmpty)))
      LoginProvider.google,
  ];

  /// google_sign_in 7: initialize 는 한 번만, 다른 호출보다 먼저.
  Future<void> _google() => _googleReady ??= GoogleSignIn.instance.initialize(
    clientId: _ios ? LoginConfig.googleIosClientId : null,
    serverClientId: LoginConfig.googleServerClientId,
  );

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
    }
  }

  @override
  Future<void> signOut() async {
    if (_googleReady == null) return;
    try {
      await GoogleSignIn.instance.signOut();
    } on Object {
      // 기기 세션만 정리하는 것이라 실패해도 로그아웃은 된다.
    }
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
      await prefs.setString(cacheKey, p.name);
    }
  }

  /// 서버 상태로 맞춘다. 못 닿으면 기억한 값을 그대로 둔다.
  Future<void> refresh() async {
    final api = _api;
    if (api == null || state.busy) return;
    try {
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      final me = await api.me();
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
    final billing = ref.read(billingServiceProvider);
    final login = ref.read(loginProvidersProvider);
    state = AccountState(provider: state.provider, busy: true);
    try {
      final credential = await login.credential(provider);
      if (credential == null) return AccountResult.cancelled;
      await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
      final me = switch (provider) {
        LoginProvider.google => await api.loginGoogle(credential),
        LoginProvider.apple => await api.loginApple(credential),
      };
      final p = LoginProvider.fromWire(me.provider) ?? provider;
      await _remember(p);
      // 결제도 이 계정으로 (크레딧·PRO 가 계정을 따라오게, ADR 0025). 못 묶어도 로그인은 된다 — 사기 전에 다시 묶는다.
      await billing.identify(me.userId);
      if (ref.mounted) state = AccountState(provider: p);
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
    state = AccountState(provider: state.provider, busy: true);
    try {
      await api.deleteAccount();
    } on Object {
      if (ref.mounted) state = AccountState(provider: state.provider);
      return false;
    }
    try {
      await _afterLeave();
    } finally {
      if (ref.mounted) {
        state = const AccountState();
        ref.invalidate(aiCreditsProvider);
      }
    }
    return true;
  }

  Future<void> _afterLeave() async {
    await _remember(null);
    await ref.read(billingServiceProvider).reset();
    await ref.read(loginProvidersProvider).signOut();
  }
}

final accountProvider = NotifierProvider<AccountNotifier, AccountState>(AccountNotifier.new);
