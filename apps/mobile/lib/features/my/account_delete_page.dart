import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/account/account_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/billing/store_links.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 계정 삭제 (App Store 5.1.1(v), Google Play 계정 삭제 요건, ADR 0026). 나 → 계정에서만 들어온다.
///
/// 순서: '되돌릴 수 없어요' 경고 → 지워지는 것 / 남는 것 → [확인했어요] 체크해야 버튼이 켜짐 → 마지막 확인 시트.
/// 서버가 지운 뒤에만 '삭제했어요'를 띄우고 나 탭으로 간다 (못 지웠으면 그대로 — 다시 시도할 수 있게).
/// 구독은 스토어에서만 해지할 수 있어서, 구독 중이면 해지하러 가는 버튼을 함께 보여준다.
class AccountDeletePage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<AccountDeletePage> createState() => _AccountDeletePageState();
}

class _AccountDeletePageState extends ConsumerState<AccountDeletePage> {
  bool _busy = false;
  bool _ack = false;

  Future<void> _delete() async {
    final l = AppLocalizations.of(context);
    final ok = await showBcSheet(
      context,
      title: l.accountDeleteSheetTitle,
      body: l.accountDeleteSheetBody,
      primary: l.accountDeleteConfirm,
      secondary: l.commonCancel,
      destructive: true,
    );
    if (ok != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _busy = true);
    final done = await ref.read(accountProvider.notifier).deleteAccount();
    if (mounted) setState(() => _busy = false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(done ? l.accountDeleteDone : l.accountDeleteFailedToast)),
      );
    if (done) router.go(Routes.my);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final c = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final e = ref.watch(entitlementsProvider);
    final credits = ref.watch(aiCreditsProvider).value;
    return Scaffold(
      appBar: BcTopBar(title: l.accountDeleteTitle),
      // 글은 스크롤, 버튼은 아래에 붙는다 (작은 폰·큰 글씨에서 넘치지 않게).
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(BcSpace.xxl),
                children: [
                  Container(
                    key: const ValueKey('account.delete.warning'),
                    padding: const EdgeInsets.all(BcSpace.lg),
                    decoration: BoxDecoration(
                      color: Color.lerp(c.surface, c.danger, 0.12),
                      borderRadius: BorderRadius.circular(BcRadius.md),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.warning_amber_rounded, color: c.danger),
                        const SizedBox(width: BcSpace.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                l.accountDeleteWarnTitle,
                                style: text.titleMedium?.copyWith(color: c.danger),
                              ),
                              const SizedBox(height: BcSpace.xs),
                              Text(l.accountDeleteWarnBody, style: text.bodyMedium),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: BcSpace.xxl),
                  _Group(
                    title: l.accountDeleteGoneTitle,
                    icon: Icons.remove_circle_outline,
                    color: c.danger,
                    items: [
                      l.accountDeleteGoneLogin,
                      if (credits != null)
                        l.accountDeleteGoneCredits(credits)
                      else
                        l.accountDeleteGoneCreditsAll,
                      l.accountDeleteGoneAi,
                    ],
                  ),
                  const SizedBox(height: BcSpace.xl),
                  _Group(
                    title: l.accountDeleteKeptTitle,
                    icon: Icons.check_circle_outline,
                    color: c.textSecondary,
                    items: [
                      l.accountDeleteKeptDevice,
                      l.accountDeleteKeptSubscription,
                      l.accountDeleteKeptRecords,
                    ],
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (e.isPro && !e.lifetime) ...[
                    OutlinedButton(
                      onPressed: () => unawaited(openStoreSubscriptions()),
                      child: Text(l.accountDeleteCancelSubscription),
                    ),
                    const SizedBox(height: BcSpace.xs),
                  ],
                  CheckboxListTile(
                    key: const ValueKey('account.delete.ack'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: _ack,
                    onChanged: _busy ? null : (v) => setState(() => _ack = v ?? false),
                    title: Text(l.accountDeleteAck),
                  ),
                  FilledButton(
                    key: const ValueKey('account.delete.confirm'),
                    style: FilledButton.styleFrom(
                      backgroundColor: c.danger,
                      minimumSize: const Size.fromHeight(BcSize.touchTarget),
                    ),
                    onPressed: _busy || !_ack ? null : () => unawaited(_delete()),
                    child: _busy
                        ? const SizedBox.square(
                            dimension: BcSize.toolIcon - BcSpace.xs,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(l.accountDeleteConfirm),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const new({required this.title, required this.icon, required this.color, required this.items});

  final String title;
  final IconData icon;
  final Color color;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: text.titleSmall),
        const SizedBox(height: BcSpace.sm),
        for (final item in items)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: BcSize.toolIcon - BcSpace.xs, color: color),
                const SizedBox(width: BcSpace.sm),
                Expanded(child: Text(item, style: text.bodyMedium)),
              ],
            ),
          ),
      ],
    );
  }
}
