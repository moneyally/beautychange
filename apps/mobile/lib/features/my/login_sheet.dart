import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// 로그인 시트 (ADR 0026·0027). 버튼은 각 회사 규정 모양: 카카오 = 공식 말풍선 심볼 + 규정 색·문구,
/// Apple = 패키지의 규정 버튼, Google = 공식 G 로고 + 규정 색·문구. 맨 아래 '이메일로 계속하기'.
Future<void> showLoginSheet(BuildContext context) => showModalBottomSheet<void>(
  // 떠 있는 탭 알약 위로 (ADR 0074).
  useRootNavigator: true,
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  builder: (_) => const LoginSheet(),
);

class LoginSheet extends ConsumerWidget {
  const new({super.key});

  Future<void> _go(BuildContext context, WidgetRef ref, LoginProvider p) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final result = await ref.read(accountProvider.notifier).signIn(p);
    final msg = switch (result) {
      AccountResult.done => l.loginDoneToast,
      AccountResult.failed => l.loginFailedToast,
      AccountResult.unavailable => l.loginUnavailableToast,
      AccountResult.cancelled => null,
    };
    if (result == AccountResult.done && navigator.mounted) navigator.pop();
    if (msg != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(msg)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final busy = ref.watch(accountProvider.select((s) => s.busy));
    // 카카오를 맨 위에 (국내 10~20대가 가장 많이 쓰는 로그인, ADR 0027).
    final providers = [...ref.watch(loginProvidersProvider).available]
      ..sort(
        (a, b) => (a == LoginProvider.kakao ? 0 : 1).compareTo(b == LoginProvider.kakao ? 0 : 1),
      );
    final dark = Theme.of(context).brightness == Brightness.dark;
    // 작은 폰·큰 글씨에서도 넘치지 않게 시트 안을 스크롤.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(BcSpace.xxl, BcSpace.lg, BcSpace.xxl, BcSpace.xxl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(l.loginSheetTitle, style: text.titleLarge),
          const SizedBox(height: BcSpace.sm),
          Text(l.loginSheetBody, style: text.bodyMedium),
          const SizedBox(height: BcSpace.xxl),
          for (final p in providers) ...[
            switch (p) {
              LoginProvider.apple => SignInWithAppleButton(
                key: const ValueKey('login.apple'),
                text: l.loginAppleLabel,
                height: BcSize.touchTarget,
                // 어두운 화면에선 흰 버튼, 밝은 화면에선 검은 버튼 (Apple HIG).
                style: dark ? SignInWithAppleButtonStyle.white : SignInWithAppleButtonStyle.black,
                borderRadius: const BorderRadius.all(Radius.circular(BcRadius.md)),
                onPressed: busy ? null : () => unawaited(_go(context, ref, p)),
              ),
              LoginProvider.google => _GoogleButton(
                label: l.loginGoogleLabel,
                onPressed: busy ? null : () => unawaited(_go(context, ref, p)),
              ),
              LoginProvider.kakao => _KakaoButton(
                label: l.loginKakaoLabel,
                onPressed: busy ? null : () => unawaited(_go(context, ref, p)),
              ),
              // 이메일은 OS 로그인 창이 아니라 아래 버튼.
              LoginProvider.email => const SizedBox.shrink(),
            },
            const SizedBox(height: BcSpace.md),
          ],
          TextButton(
            key: const ValueKey('login.email'),
            onPressed: busy
                ? null
                : () {
                    final router = GoRouter.of(context);
                    Navigator.of(context).pop();
                    unawaited(router.push(Routes.emailLogin));
                  },
            child: Text(l.loginEmailButton),
          ),
          if (busy) const LinearProgressIndicator(key: ValueKey('login.busy')),
        ],
      ),
    );
  }
}

/// Google 브랜딩 가이드라인: 공식 G 로고(바꾸지 않음) + 규정 바탕·테두리·글자 색 + 공식 문구.
class _GoogleButton extends StatelessWidget {
  const new({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = BcTheme.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return OutlinedButton(
      key: const ValueKey('login.google'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(BcSize.touchTarget),
        backgroundColor: c.googleButton,
        foregroundColor: c.onGoogleButton,
        side: BorderSide(color: c.googleButtonBorder),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(BcRadius.md)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(
            dark ? 'assets/brand/google_g_dark.png' : 'assets/brand/google_g_light.png',
            width: BcSize.toolIcon - BcSpace.xs,
            height: BcSize.toolIcon - BcSpace.xs,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: BcSpace.md),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}

/// 카카오 로그인 디자인 가이드: 바탕 #FEE500, 공식 말풍선 심볼(검정, 바꾸지 않음), 글자 검정 85%, 공식 문구.
/// 심볼은 카카오가 배포한 로그인 리소스에서 잘라 쓴다 (docs/assets/KAKAO_SYMBOL_NOTICE.md).
class _KakaoButton extends StatelessWidget {
  const new({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final c = BcTheme.of(context);
    return FilledButton(
      key: const ValueKey('login.kakao'),
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(BcSize.touchTarget),
        backgroundColor: c.kakaoButton,
        foregroundColor: c.onKakaoButton,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(BcRadius.md)),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Image.asset(
            'assets/brand/kakao_symbol.png',
            width: BcSize.toolIcon - BcSpace.xs,
            height: BcSize.toolIcon - BcSpace.xs,
            excludeFromSemantics: true,
          ),
          const SizedBox(width: BcSpace.md),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
  }
}
