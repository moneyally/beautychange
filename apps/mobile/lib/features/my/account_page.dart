import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 나 → 계정 (ADR 0026·0058): 로그인 방법 더하기·빼기 · 비밀번호 바꾸기 · 로그인한 기기 · 로그아웃 · 계정 삭제.
/// 로그인했을 때만 들어온다.
class AccountPage extends ConsumerWidget {
  const new({super.key});

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.accountLogoutSheetTitle,
      body: l.accountLogoutSheetBody,
      primary: l.accountLogoutButton,
      secondary: l.commonCancel,
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    await ref.read(accountProvider.notifier).signOut();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l.accountLogoutDoneToast)));
    router.go(Routes.my);
  }

  /// 서버 일 하나 → 되면 [done], 안 되면 이유. 창을 닫은 것은 조용히.
  static Future<void> _run(
    BuildContext context,
    Future<String?> Function() work, {
    String? done,
  }) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final text = switch (await work()) {
      null => done,
      'cancelled' || 'busy' => null,
      'login_taken' => l.accountLinkTaken,
      'login_unavailable' => l.loginUnavailableToast,
      _ => l.accountManageFailed,
    };
    if (text == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  static String _name(AppLocalizations l, LoginProvider? p) => switch (p) {
    LoginProvider.apple => l.myAccountApple,
    LoginProvider.google => l.myAccountGoogle,
    LoginProvider.kakao => l.myAccountKakao,
    LoginProvider.email => l.myAccountEmail,
    null => '',
  };

  Future<void> _unlink(BuildContext context, WidgetRef ref, LoginProvider p) async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.accountUnlinkSheetTitle(_name(l, p)),
      body: l.accountUnlinkSheetBody,
      primary: l.accountUnlinkButton,
      secondary: l.commonCancel,
    );
    if (ok != true || !context.mounted) return;
    await _run(
      context,
      () => ref.read(accountProvider.notifier).removeLogin(p),
      done: l.accountUnlinkedToast,
    );
  }

  Future<void> _dropDevice(BuildContext context, WidgetRef ref, [String? id]) async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.accountDevicesSheetTitle,
      body: l.accountDevicesSheetBody,
      primary: l.accountLogoutButton,
      secondary: l.commonCancel,
    );
    if (ok != true || !context.mounted) return;
    await _run(
      context,
      () => ref.read(accountProvider.notifier).removeDevice(id),
      done: l.accountLogoutDoneToast,
    );
  }

  List<Widget> _logins(
    BuildContext context,
    WidgetRef ref,
    AccountInfo info, {
    required bool busy,
  }) {
    final l = AppLocalizations.of(context);
    final has = {for (final e in info.logins) ?LoginProvider.fromWire(e.provider): e.email};
    final more = [
      for (final p in ref.watch(loginProvidersProvider).available)
        if (!has.containsKey(p)) p,
    ];
    return [
      for (final MapEntry(key: p, value: email) in has.entries)
        ListTile(
          key: ValueKey('account.login.${p.name}'),
          title: Text(_name(l, p)),
          subtitle: email == null ? null : Text(email),
          // 마지막 하나는 못 뺀다 (다시 못 들어온다).
          trailing: has.length < 2
              ? null
              : TextButton(
                  key: ValueKey('account.unlink.${p.name}'),
                  onPressed: busy ? null : () => unawaited(_unlink(context, ref, p)),
                  child: Text(l.accountUnlinkButton),
                ),
        ),
      for (final p in more)
        ListTile(
          key: ValueKey('account.more.${p.name}'),
          title: Text(_name(l, p)),
          textColor: BcTheme.of(context).textSecondary,
          trailing: TextButton(
            key: ValueKey('account.link.${p.name}'),
            onPressed: busy
                ? null
                : () => unawaited(
                    _run(
                      context,
                      () => ref.read(accountProvider.notifier).addLogin(p),
                      done: l.accountLinkedToast,
                    ),
                  ),
            child: Text(l.accountLinkButton),
          ),
        ),
      if (has.containsKey(LoginProvider.email))
        ListTile(
          key: const ValueKey('account.password'),
          leading: const Icon(Icons.lock_outline),
          title: Text(l.resetSubmitButton),
          enabled: !busy,
          onTap: () => context.push(Routes.passwordChange),
        ),
    ];
  }

  List<Widget> _devices(
    BuildContext context,
    WidgetRef ref,
    AccountInfo info, {
    required bool busy,
  }) {
    final l = AppLocalizations.of(context);
    final others = info.devices.where((d) => !d.current).length;
    return [
      _Section(l.accountDevicesTitle),
      for (final d in info.devices)
        ListTile(
          key: ValueKey('account.device.${d.id}'),
          leading: const Icon(Icons.smartphone_outlined),
          title: Text(switch (d.platform) {
            'ios' => l.accountDeviceIos,
            'android' => l.accountDeviceAndroid,
            _ => l.accountDeviceOther,
          }),
          subtitle: Text(
            d.current ? l.accountDeviceThis : l.accountDeviceSeen(d.lastSeen.toLocal()),
          ),
          trailing: d.current
              ? null
              : TextButton(
                  key: ValueKey('account.device.out.${d.id}'),
                  onPressed: busy ? null : () => unawaited(_dropDevice(context, ref, d.id)),
                  child: Text(l.accountLogoutButton),
                ),
        ),
      if (others > 1)
        ListTile(
          key: const ValueKey('account.device.others'),
          leading: const Icon(Icons.phonelink_erase_outlined),
          title: Text(l.accountDevicesOthersButton),
          enabled: !busy,
          onTap: () => unawaited(_dropDevice(context, ref)),
        ),
    ];
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final account = ref.watch(accountProvider);
    final info = ref.watch(accountInfoProvider);
    final value = info.value;
    // 다른 기기에서 이 기기를 끊었으면 여기 있을 이유가 없다.
    ref.listen(accountProvider, (before, now) {
      if ((before?.signedIn ?? false) && !now.signedIn) GoRouter.of(context).go(Routes.my);
    });
    final busy = account.busy;
    final email = account.provider == LoginProvider.email;
    return Scaffold(
      appBar: BcTopBar(
        title: l.accountTitle,
        bottom: busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(BcSpace.xs),
                child: LinearProgressIndicator(key: ValueKey('account.busy')),
              )
            : null,
      ),
      body: ListView(
        children: [
          _Section(l.accountLoginsTitle),
          if (value != null)
            ..._logins(context, ref, value, busy: busy)
          else ...[
            // 서버 답을 기다리는 동안에도 어떤 계정인지는 바로 보인다.
            ListTile(
              key: const ValueKey('account.provider'),
              title: Text(_name(l, account.provider)),
            ),
            if (info.hasError)
              ListTile(
                key: const ValueKey('account.error'),
                title: Text(keepWords(l.accountLoadFailed)),
                trailing: TextButton(
                  key: const ValueKey('account.retry'),
                  onPressed: () => ref.invalidate(accountInfoProvider),
                  child: Text(l.commonRetry),
                ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.xs),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: BcSpace.xs,
              children: [
                if (value != null && value.logins.length < 2)
                  KeepWordsText(l.accountLoginsNote, style: text.bodySmall),
                KeepWordsText(
                  email ? l.accountPrivacyNoteEmail : l.accountPrivacyNote,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
          if (value != null) ..._devices(context, ref, value, busy: busy),
          const SizedBox(height: BcSpace.xxl),
          ListTile(
            key: const ValueKey('account.logout'),
            leading: const Icon(Icons.logout),
            title: Text(l.accountLogoutButton),
            enabled: !busy && account.signedIn,
            onTap: () => unawaited(_signOut(context, ref)),
          ),
          ListTile(
            key: const ValueKey('account.delete'),
            leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
            title: Text(l.accountDeleteTitle),
            textColor: Theme.of(context).colorScheme.error,
            enabled: !busy && account.signedIn,
            onTap: () => context.push(Routes.deleteAccount),
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const new(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.lg, BcSpace.xl, BcSpace.xs),
    child: Semantics(
      header: true,
      child: Text(title, style: Theme.of(context).textTheme.titleSmall),
    ),
  );
}
