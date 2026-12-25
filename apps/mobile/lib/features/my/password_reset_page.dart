import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/my/email_login_page.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 비밀번호 찾기 (ADR 0027): ① 이메일 → 번호 받기 ② 받은 6자리 + 새 비밀번호 → 바꾸고 이 기기로 로그인.
/// 가입하지 않은 이메일이어도 똑같이 '보냈어요'라고 한다 (누가 가입했는지 알 수 없게).
class PasswordResetPage extends ConsumerStatefulWidget {
  const new({this.initialEmail = '', super.key});

  final String initialEmail;

  @override
  ConsumerState<PasswordResetPage> createState() => _PasswordResetPageState();
}

class _PasswordResetPageState extends ConsumerState<PasswordResetPage> {
  late final _email = TextEditingController(text: widget.initialEmail);
  final _code = TextEditingController();
  final _password = TextEditingController();
  String? _sentTo;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final l = AppLocalizations.of(context);
    final email = _email.text.trim();
    if (localEmailError(email) case final e?) {
      setState(() => _error = emailErrorText(l, e));
      return;
    }
    setState(() => _error = null);
    final error = await ref.read(accountProvider.notifier).sendResetCode(email);
    if (!mounted || error == 'busy') return;
    setState(() {
      if (error == null) {
        _sentTo = email;
        _code.clear();
      } else {
        _error = emailErrorText(l, error);
      }
    });
  }

  Future<void> _finish() async {
    final l = AppLocalizations.of(context);
    final email = _sentTo;
    if (email == null) return;
    final code = _code.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      setState(() => _error = l.resetErrorBadCode);
      return;
    }
    if (localPasswordError(_password.text) case final e?) {
      setState(() => _error = emailErrorText(l, e));
      return;
    }
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    final error = await ref
        .read(accountProvider.notifier)
        .resetPassword(email, code, _password.text);
    if (!mounted) return;
    if (error == null) {
      TextInput.finishAutofillContext();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.resetDoneToast)));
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
    final sentTo = _sentTo;
    return Scaffold(
      appBar: BcTopBar(title: l.resetTitle),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BcSpace.xl),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                KeepWordsText(
                  sentTo == null ? l.resetBody : l.resetSentBody(sentTo),
                  key: const ValueKey('reset.body'),
                  style: text.bodyMedium,
                ),
                const SizedBox(height: BcSpace.xl),
                if (sentTo == null) ...[
                  TextField(
                    key: const ValueKey('reset.email'),
                    controller: _email,
                    enabled: !busy,
                    keyboardType: TextInputType.emailAddress,
                    autocorrect: false,
                    enableSuggestions: false,
                    autofillHints: const [AutofillHints.email, AutofillHints.username],
                    decoration: InputDecoration(labelText: l.emailFieldLabel),
                    onSubmitted: (_) => unawaited(_send()),
                  ),
                ] else ...[
                  TextField(
                    key: const ValueKey('reset.code'),
                    controller: _code,
                    enabled: !busy,
                    keyboardType: TextInputType.number,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(6),
                    ],
                    autofillHints: const [AutofillHints.oneTimeCode],
                    decoration: InputDecoration(labelText: l.resetCodeLabel),
                  ),
                  const SizedBox(height: BcSpace.md),
                  PasswordField(
                    key: const ValueKey('reset.password'),
                    controller: _password,
                    enabled: !busy,
                    label: l.resetNewPasswordLabel,
                    hint: l.passwordNewHint,
                    newPassword: true,
                    shown: _show,
                    onToggle: () => setState(() => _show = !_show),
                    onSubmitted: (_) => unawaited(_finish()),
                  ),
                  const SizedBox(height: BcSpace.md),
                  KeepWordsText(l.resetOtherDevicesNote, style: text.bodySmall),
                ],
                if (_error case final e?) ...[
                  const SizedBox(height: BcSpace.md),
                  Text(
                    e,
                    key: const ValueKey('reset.error'),
                    style: text.bodyMedium?.copyWith(color: c.danger),
                  ),
                ],
                const SizedBox(height: BcSpace.xl),
                FilledButton(
                  key: const ValueKey('reset.submit'),
                  onPressed: busy ? null : () => unawaited(sentTo == null ? _send() : _finish()),
                  child: busy
                      ? const SizedBox.square(
                          dimension: BcSize.toolIcon - BcSpace.xs,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(sentTo == null ? l.resetSendButton : l.resetSubmitButton),
                ),
                if (sentTo != null) ...[
                  const SizedBox(height: BcSpace.sm),
                  TextButton(
                    key: const ValueKey('reset.resend'),
                    onPressed: busy ? null : () => unawaited(_send()),
                    child: Text(l.resetResendButton),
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
