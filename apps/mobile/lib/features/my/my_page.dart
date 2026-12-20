import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/billing/store_links.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/design/tokens.g.dart';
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
            onTap: () {
              if (e.isPro && !e.lifetime) {
                unawaited(openStoreSubscriptions());
              } else if (!e.isPro) {
                unawaited(context.push(Routes.paywallFor(EvTrigger.settings)));
              }
            },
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
}
