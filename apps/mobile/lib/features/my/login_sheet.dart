import 'dart:async';

import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

/// 로그인 시트 (ADR 0026). 버튼은 각 회사 규정 모양: Apple = 패키지의 규정 버튼, Google = 공식 G 로고 + 규정 색·문구.
Future<void> showLoginSheet(BuildContext context) => showModalBottomSheet<void>(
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
    final providers = ref.watch(loginProvidersProvider).available;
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
            },
            const SizedBox(height: BcSpace.md),
          ],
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
