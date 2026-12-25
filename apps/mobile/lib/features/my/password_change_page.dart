import 'dart:async';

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

/// 로그인한 채로 비밀번호 바꾸기 (ADR 0058). 지금 비밀번호를 다시 묻고, 바꾸면 다른 기기는 로그아웃된다.
class PasswordChangePage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<PasswordChangePage> createState() => _PasswordChangePageState();
}

class _PasswordChangePageState extends ConsumerState<PasswordChangePage> {
  final _current = TextEditingController();
  final _next = TextEditingController();
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l = AppLocalizations.of(context);
    final local = _current.text.isEmpty
        ? l.passwordErrorCurrent
        : switch (localPasswordError(_next.text)) {
            null => _next.text == _current.text ? l.passwordErrorSame : null,
            final code => emailErrorText(l, code),
          };
    setState(() => _error = local);
    if (local != null) return;
    final messenger = ScaffoldMessenger.of(context);
    final error = await ref
        .read(accountProvider.notifier)
        .changePassword(_current.text, _next.text);
    if (!mounted || error == 'busy') return;
    if (error == null) {
      TextInput.finishAutofillContext();
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l.resetDoneToast)));
      context.pop();
      return;
    }
    setState(
      () => _error = switch (error) {
        'bad_login' => l.passwordErrorCurrent,
        'too_many_attempts' ||
        'password_too_common' ||
        'password_too_short' ||
        'password_same' => emailErrorText(l, error),
        _ => l.accountManageFailed,
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final busy = ref.watch(accountProvider.select((s) => s.busy));
    void toggle() => setState(() => _show = !_show);
    return Scaffold(
      appBar: BcTopBar(title: l.resetSubmitButton),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(BcSpace.xl),
          child: AutofillGroup(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PasswordField(
                  key: const ValueKey('password.current'),
                  controller: _current,
                  enabled: !busy,
                  label: l.passwordCurrentLabel,
                  shown: _show,
                  onToggle: toggle,
                ),
                const SizedBox(height: BcSpace.md),
                PasswordField(
                  key: const ValueKey('password.next'),
                  controller: _next,
                  enabled: !busy,
                  label: l.resetNewPasswordLabel,
                  hint: l.passwordNewHint,
                  newPassword: true,
                  shown: _show,
                  onToggle: toggle,
                  onSubmitted: (_) => unawaited(_submit()),
                ),
                const SizedBox(height: BcSpace.md),
                KeepWordsText(l.resetOtherDevicesNote, style: text.bodySmall),
                if (_error case final e?) ...[
                  const SizedBox(height: BcSpace.md),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      e,
                      key: const ValueKey('password.error'),
                      style: text.bodyMedium?.copyWith(color: BcTheme.of(context).danger),
                    ),
                  ),
                ],
                const SizedBox(height: BcSpace.xl),
                FilledButton(
                  key: const ValueKey('password.submit'),
                  onPressed: busy ? null : () => unawaited(_submit()),
                  child: busy
                      ? const SizedBox.square(
                          dimension: BcSize.toolIcon - BcSpace.xs,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(l.resetSubmitButton),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
