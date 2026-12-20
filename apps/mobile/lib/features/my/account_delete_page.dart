import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/billing/store_links.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:material_ui/material_ui.dart';

/// 계정 삭제 (App Store 5.1.1(v), Google Play 계정 삭제 요건). 로그인했을 때만 들어올 수 있다.
///
/// 구독은 스토어에서만 해지할 수 있어서, 구독 중이면 해지하러 가는 버튼을 함께 보여준다.
class AccountDeletePage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountDeletePage> createState() => _AccountDeletePageState();
}

class _AccountDeletePageState extends ConsumerState<AccountDeletePage> {
  bool _busy = false;

  Future<void> _delete() async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.accountDeleteTitle,
      body: l.accountDeleteBody,
      primary: l.accountDeleteConfirm,
      secondary: l.commonCancel,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await ref.read(accountServiceProvider).deleteAccount();
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text(l.accountDeleteDone)));
      context.popOrHome();
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.commonErrorGeneric)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final e = ref.watch(entitlementsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.accountDeleteTitle)),
      body: Padding(
        padding: const EdgeInsets.all(BcSpace.xxl),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.accountDeleteBody, style: Theme.of(context).textTheme.bodyLarge),
            const Spacer(),
            if (e.isPro && !e.lifetime) ...[
              OutlinedButton(
                onPressed: () => unawaited(openStoreSubscriptions()),
                child: Text(l.accountDeleteCancelSubscription),
              ),
              const SizedBox(height: BcSpace.sm),
            ],
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Theme.of(context).colorScheme.error),
              onPressed: _busy ? null : () => unawaited(_delete()),
              child: Text(l.accountDeleteConfirm),
            ),
          ],
        ),
      ),
    );
  }
}
