import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 서버 오류 코드 → 화면 문구 (ADR 0027). 모르는 코드는 '다시 해 주세요'.
String emailErrorText(AppLocalizations l, String code) => switch (code) {
  'email_taken' => l.emailErrorTaken,
  'bad_login' => l.emailErrorBadLogin,
  'too_many_attempts' => l.emailErrorTooMany,
  'password_too_short' => l.emailErrorShort,
  'password_too_common' => l.emailErrorCommon,
  'password_too_long' => l.emailErrorLong,
  'password_same' => l.passwordErrorSame,
  'bad_email' => l.emailErrorBadEmail,
  'minor_restricted' => l.emailErrorMinor,
  'bad_code' => l.resetErrorBadCode,
  'code_expired' => l.resetErrorExpired,
  'login_unavailable' => l.loginUnavailableToast,
  _ => l.loginFailedToast,
};

/// 서버에 보내기 전 앱에서 먼저 막는 것 (서버도 같은 규칙으로 다시 본다).
String? localEmailError(String email) {
  final e = email.trim();
  final at = e.indexOf('@');
  final ok = at > 0 && at == e.lastIndexOf('@') && e.substring(at + 1).contains('.');
  return ok && !e.contains(' ') ? null : 'bad_email';
}

String? localPasswordError(String password) {
  final n = password.characters.length;
  if (n < 8) return 'password_too_short';
  if (n > 128) return 'password_too_long';
  return null;
}

/// 이메일 로그인·가입 (나 → 로그인 시트 → 이메일로 계속하기).
class EmailLoginPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<EmailLoginPage> createState() => _EmailLoginPageState();
}

class _EmailLoginPageState extends ConsumerState<EmailLoginPage> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _signUp = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l = AppLocalizations.of(context);
    final email = _email.text.trim();
    final local = localEmailError(email) ?? localPasswordError(_password.text);
    if (local != null && (_signUp || local == 'bad_email')) {
      setState(() => _error = emailErrorText(l, local));
      return;
    }
    setState(() => _error = null);
    final account = ref.read(accountProvider.notifier);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final error = _signUp
        ? await account.signUpWithEmail(email, _password.text)
        : await account.signInWithEmail(email, _password.text);
    if (!mounted) return;
    if (error == null) {
      TextInput.finishAutofillContext();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.loginDoneToast)));
      router.go(Routes.my);
      return;
    }
    if (error != 'busy') setState(() => _error = emailErrorText(l, error));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final busy = ref.watch(accountProvider.select((s) => s.busy));
    final canReset = ref.watch(authOptionsProvider).value?.passwordReset ?? false;
    return Scaffold(
      appBar: BcTopBar(title: l.emailTitle),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BcSpace.xl),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<bool>(
                  key: const ValueKey('email.mode'),
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(value: false, label: Text(l.emailModeSignIn)),
                    ButtonSegment(value: true, label: Text(l.emailModeSignUp)),
                  ],
                  selected: {_signUp},
                  onSelectionChanged: busy
                      ? null
                      : (s) => setState(() {
                          _signUp = s.first;
                          _error = null;
                        }),
                ),
                const SizedBox(height: BcSpace.xl),
                if (_signUp) ...[
                  KeepWordsText(l.emailSignUpBody, style: text.bodySmall),
                  const SizedBox(height: BcSpace.lg),
                ],
                TextField(
                  key: const ValueKey('email.address'),
                  controller: _email,
                  enabled: !busy,
                  keyboardType: TextInputType.emailAddress,
                  textInputAction: TextInputAction.next,
                  autocorrect: false,
                  enableSuggestions: false,
                  autofillHints: const [AutofillHints.email, AutofillHints.username],
                  maxLength: 254,
                  buildCounter: _noCounter,
                  decoration: InputDecoration(labelText: l.emailFieldLabel),
                ),
                const SizedBox(height: BcSpace.md),
                PasswordField(
                  key: const ValueKey('email.password'),
                  controller: _password,
                  enabled: !busy,
                  label: l.passwordFieldLabel,
                  hint: _signUp ? l.passwordNewHint : null,
                  newPassword: _signUp,
                  shown: _show,
                  onToggle: () => setState(() => _show = !_show),
                  onSubmitted: (_) => unawaited(_submit()),
                ),
                if (_error case final e?) ...[
                  const SizedBox(height: BcSpace.md),
                  Text(
                    e,
                    key: const ValueKey('email.error'),
                    style: text.bodyMedium?.copyWith(color: c.danger),
                  ),
                ],
                const SizedBox(height: BcSpace.xl),
                FilledButton(
                  key: const ValueKey('email.submit'),
                  onPressed: busy ? null : () => unawaited(_submit()),
                  child: busy
                      ? const SizedBox.square(
                          dimension: BcSize.toolIcon - BcSpace.xs,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_signUp ? l.emailSignUpButton : l.emailSignInButton),
                ),
                if (!_signUp && canReset) ...[
                  const SizedBox(height: BcSpace.sm),
                  TextButton(
                    key: const ValueKey('email.forgot'),
                    onPressed: busy
                        ? null
                        : () => unawaited(
                            context.push(Routes.passwordResetWith(email: _email.text.trim())),
                          ),
                    child: Text(l.emailForgotButton),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget? _noCounter(
  BuildContext context, {
  required int currentLength,
  required bool isFocused,
  required int? maxLength,
}) => null;

/// 비밀번호 칸: 늘 가려서 시작, 눈 아이콘으로 잠깐 보기. 비밀번호 관리자 자동 채우기 (새 비밀번호면 만들어 주기).
class PasswordField extends StatelessWidget {
  const new({
    required this.controller,
    required this.label,
    required this.shown,
    required this.onToggle,
    this.hint,
    this.newPassword = false,
    this.enabled = true,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final bool shown;
  final bool newPassword;
  final bool enabled;
  final VoidCallback onToggle;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return TextField(
      controller: controller,
      enabled: enabled,
      obscureText: !shown,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      autofillHints: [if (newPassword) AutofillHints.newPassword else AutofillHints.password],
      maxLength: 128,
      buildCounter: _noCounter,
      onSubmitted: onSubmitted,
      decoration: InputDecoration(
        labelText: label,
        helperText: hint,
        suffixIcon: IconButton(
          tooltip: shown ? l.passwordHideTooltip : l.passwordShowTooltip,
          icon: Icon(shown ? Icons.visibility_off_outlined : Icons.visibility_outlined),
          onPressed: onToggle,
        ),
      ),
    );
  }
}
