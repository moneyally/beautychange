import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 나 → 계정 (ADR 0026): 로그인 방식 · 로그아웃 · 계정 삭제. 로그인했을 때만 들어온다.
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

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final account = ref.watch(accountProvider);
    final provider = account.provider;
    return Scaffold(
      appBar: AppBar(title: Text(l.accountTitle)),
      body: ListView(
        children: [
          ListTile(
            key: const ValueKey('account.provider'),
            title: Text(l.accountProviderLabel),
            trailing: Text(switch (provider) {
              LoginProvider.apple => l.myAccountApple,
              LoginProvider.google => l.myAccountGoogle,
              LoginProvider.kakao => l.myAccountKakao,
              LoginProvider.email => l.myAccountEmail,
              null => '',
            }),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.xs),
            child: Text(
              provider == LoginProvider.email ? l.accountPrivacyNoteEmail : l.accountPrivacyNote,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          const Divider(height: BcSpace.xxl),
          ListTile(
            key: const ValueKey('account.logout'),
            leading: const Icon(Icons.logout),
            title: Text(l.accountLogoutButton),
            enabled: !account.busy && provider != null,
            onTap: () => unawaited(_signOut(context, ref)),
          ),
          ListTile(
            key: const ValueKey('account.delete'),
            leading: Icon(Icons.delete_outline, color: Theme.of(context).colorScheme.error),
            title: Text(l.accountDeleteTitle),
            textColor: Theme.of(context).colorScheme.error,
            enabled: !account.busy && provider != null,
            onTap: () => context.push(Routes.deleteAccount),
          ),
        ],
      ),
    );
  }
}
