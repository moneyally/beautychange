import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_sheet.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// 내 정보 탭. 아직 서버가 없는 기능(로그인·프리셋 동기화)은 붙을 때 넣는다.
class MyPage extends ConsumerWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final e = ref.watch(entitlementsProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.myTitle)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.md),
            child: Text(
              e.isPro
                  ? l.subscriptionCurrent(e.lifetime ? l.paywallLifetime : 'PRO')
                  : l.subscriptionFree,
              style: theme.textTheme.bodyLarge,
            ),
          ),
          ListTile(
            leading: const Icon(Icons.workspace_premium_outlined),
            title: Text(e.isPro ? l.subscriptionManage : l.mySubscription),
            // 평생 이용권은 관리할 구독이 없다 → 누를 수 없게 (빈 탭 금지, 설계서 9장).
            onTap: e.lifetime
                ? null
                : () {
                    if (e.isPro) {
                      unawaited(ref.read(billingServiceProvider).manageSubscriptions());
                    } else {
                      unawaited(context.push(Routes.paywallFor(EvTrigger.settings)));
                    }
                  },
          ),
          // 산 게 있을 때만. 해지·환불은 스토어가 하지만 찾아가는 길은 앱이 바로 열어 준다.
          if (e.isPro)
            ListTile(
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(l.myRefund),
              onTap: () => unawaited(_refund(context, ref)),
            ),
          ListTile(
            key: const ValueKey('my.works'),
            leading: const Icon(Icons.photo_library_outlined),
            title: Text(l.myWorks),
            subtitle: ref.watch(aiApiProvider) == null ? null : Text(l.myWorksSubtitle),
            onTap: () => context.push(Routes.projects),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: Text(l.mySettings),
            onTap: () => context.push(Routes.settings),
          ),
          if (AppLinks.support.isNotEmpty)
            ListTile(
              leading: const Icon(Icons.help_outline),
              title: Text(l.myHelp),
              onTap: () => unawaited(
                launchUrl(Uri.parse(AppLinks.support), mode: LaunchMode.inAppBrowserView),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _refund(BuildContext context, WidgetRef ref) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showBcSheet(
      context,
      title: l.refundSheetTitle,
      body: Theme.of(context).platform == TargetPlatform.iOS
          ? l.refundBodyIos
          : l.refundBodyAndroid,
      primary: l.refundRequestButton,
      secondary: l.commonClose,
    );
    if (ok != true) return;
    final out = await ref.read(billingServiceProvider).requestRefund();
    final msg = switch (out) {
      RefundOutcome.requested => l.refundSentToast,
      RefundOutcome.failed => l.refundFailedToast,
      RefundOutcome.cancelled || RefundOutcome.openedStore => null,
    };
    if (msg != null) messenger.showSnackBar(SnackBar(content: Text(msg)));
  }
}
