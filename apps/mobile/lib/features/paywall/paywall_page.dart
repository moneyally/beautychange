import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/billing/products.g.dart';
import 'package:beautychange/core/config/app_links.g.dart';
import 'package:beautychange/core/config/remote_config.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// PRO 결제 화면 (설계서 11장).
///
/// 가격은 스토어가 준 현지화 문자열만 쓴다. 무료 체험이 있으면 끝나는 날짜와 결제 금액을
/// 버튼 바로 위에 적는다 (App Store 3.1.2, Google Play 구독 정책).
class PaywallPage extends ConsumerStatefulWidget {
  const new({required this.trigger, super.key});

  final EvTrigger trigger;

  @override
  ConsumerState<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends ConsumerState<PaywallPage> {
  String? _selectedId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).paywallView(trigger: widget.trigger);
  }

  /// 구독·평생 상품만 보여준다. 크레딧은 크레딧 화면에서 판다.
  static List<StoreOffer> _plans(List<StoreOffer> offers, RemoteConfigValues rc) => [
    for (final o in offers)
      if (o.product.entitlement == entitlementPro)
        if (o.product.remoteFlag != 'show_lifetime' || rc.showLifetime) o,
  ];

  StoreOffer? _selected(List<StoreOffer> plans) {
    if (plans.isEmpty) return null;
    return plans.where((o) => o.product.id == _selectedId).firstOrNull ??
        plans.where((o) => o.product.primary).firstOrNull ??
        plans.first;
  }

  /// ISO 8601 기간의 일 수 (P3D, P1W). 모르면 원격 설정 값.
  static int _trialDays(String? period, int fallback) {
    final m = RegExp(r'^P(\d+)([DW])$').firstMatch(period ?? '');
    if (m == null) return fallback;
    final n = int.parse(m[1]!);
    return m[2] == 'W' ? n * 7 : n;
  }

  Future<void> _buy(StoreOffer offer) async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final analytics = ref.read(analyticsProvider);
    setState(() => _busy = true);
    final outcome = await ref.read(billingServiceProvider).purchase(offer);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (outcome) {
      case Purchased(:final entitlements):
        ref.read(entitlementsProvider.notifier).entitlements = entitlements;
        if (offer.trial != null) {
          analytics.trialStart(product: offer.product.id);
        } else {
          analytics.purchase(product: offer.product.id);
        }
        context.popOrHome(true);
      case PurchaseCancelled():
        break;
      case PurchaseFailed():
        messenger.showSnackBar(SnackBar(content: Text(l.paywallPurchaseFailed)));
    }
  }

  Future<void> _restore() async {
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final e = await ref.read(billingServiceProvider).restore();
      if (!mounted) return;
      ref.read(entitlementsProvider.notifier).entitlements = e;
      messenger.showSnackBar(
        SnackBar(content: Text(e.isPro ? l.paywallRestoreDone : l.paywallRestoreNone)),
      );
      if (e.isPro) context.popOrHome(true);
    } on Object {
      messenger.showSnackBar(SnackBar(content: Text(l.commonErrorGeneric)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rc = ref.watch(remoteConfigProvider);
    final offers = ref.watch(storeOffersProvider);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: l.commonClose,
          icon: const Icon(Icons.close),
          onPressed: () => context.popOrHome(false),
        ),
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                  children: [
                    Text(l.paywallTitle, style: theme.textTheme.headlineMedium),
                    const SizedBox(height: BcSpace.xl),
                    for (final b in [
                      l.paywallBenefitTools,
                      l.paywallBenefitWatermark,
                      // l.paywallBenefitCredits: 서버가 PRO 크레딧을 실제로 주기 시작하면(로드맵 S5) 다시 넣는다.
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: BcSpace.md),
                        child: Row(
                          children: [
                            Icon(Icons.check, color: BcTheme.of(context).accentText),
                            const SizedBox(width: BcSpace.md),
                            Expanded(child: Text(b, style: theme.textTheme.bodyLarge)),
                          ],
                        ),
                      ),
                    const SizedBox(height: BcSpace.xl),
                    ...switch (offers) {
                      AsyncData(:final value) when _plans(value, rc).isNotEmpty => [
                        for (final o in _plans(value, rc))
                          _PlanTile(
                            offer: o,
                            selected: o == _selected(_plans(value, rc)),
                            onTap: () => setState(() => _selectedId = o.product.id),
                            trialDays: o.trial == null ? null : _trialDays(o.trial, rc.trialDays),
                          ),
                      ],
                      AsyncLoading() => const [
                        Padding(
                          padding: EdgeInsets.all(BcSpace.xxl),
                          child: Center(child: CircularProgressIndicator()),
                        ),
                      ],
                      _ => [_Unavailable(onRetry: () => ref.invalidate(storeOffersProvider))],
                    },
                  ],
                ),
              ),
              // 결제 버튼과 고지는 스크롤과 상관없이 항상 보이게 아래에 붙인다. 글자를 키워 이 칸이
              // 화면 대부분을 차지하면 넘치는 대신 이 칸 안에서 스크롤한다 (위 혜택 목록도 남게).
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * _checkoutMaxShare),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(BcSpace.xxl, BcSpace.md, BcSpace.xxl, 0),
                        child: _Checkout(
                          selected: switch (offers) {
                            AsyncData(:final value) => _selected(_plans(value, rc)),
                            _ => null,
                          },
                          trialDays: (o) => _trialDays(o.trial, rc.trialDays),
                          busy: _busy,
                          onBuy: (o) => unawaited(_buy(o)),
                        ),
                      ),
                      Wrap(
                        alignment: WrapAlignment.center,
                        children: [
                          TextButton(
                            onPressed: _busy ? null : () => unawaited(_restore()),
                            child: Text(l.paywallRestore),
                          ),
                          if (AppLinks.terms.isNotEmpty)
                            TextButton(
                              onPressed: () => unawaited(_open(AppLinks.terms)),
                              child: Text(l.paywallTerms),
                            ),
                          if (AppLinks.privacy.isNotEmpty)
                            TextButton(
                              onPressed: () => unawaited(_open(AppLinks.privacy)),
                              child: Text(l.paywallPrivacy),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 아래 결제 칸이 쓸 수 있는 화면 높이 비율.
  static const _checkoutMaxShare = 0.6;

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
}

class _PlanTile extends StatelessWidget {
  const new({
    required this.offer,
    required this.selected,
    required this.onTap,
    required this.trialDays,
  });

  final StoreOffer offer;
  final bool selected;
  final VoidCallback onTap;
  final int? trialDays;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final theme = Theme.of(context);
    final price = offer.priceString;
    final (name, line) = switch (offer.product.period) {
      'P1W' => (l.paywallWeekly, l.paywallPerWeek(price)),
      'P1M' => (l.paywallMonthly, l.paywallPerMonth(price)),
      'P1Y' => (
        l.paywallYearly,
        [
          if (trialDays == null) l.paywallPerYear(price) else l.paywallTrialLine(trialDays!, price),
          if (offer.perMonthString case final m?) l.paywallPerMonthApprox(m),
        ].join(' · '),
      ),
      _ => (l.paywallLifetime, l.paywallOnce(price)),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: BcSpace.sm),
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          child: Container(
            padding: const EdgeInsets.all(BcSpace.lg),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(BcRadius.lg),
              border: Border.all(color: selected ? p.accent : p.border, width: selected ? 2 : 1),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? p.accent : p.textTertiary,
                ),
                const SizedBox(width: BcSpace.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(name, style: theme.textTheme.titleMedium),
                      Text(line, style: theme.textTheme.bodyMedium),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Unavailable extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return Column(
      children: [
        Text(
          l.commonErrorGeneric,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: BcSpace.md),
        OutlinedButton(onPressed: onRetry, child: Text(l.commonRetry)),
      ],
    );
  }
}

/// 체험 고지 + 결제 버튼. 상품을 아직 못 받았으면 버튼을 끈다.
class _Checkout extends StatelessWidget {
  const new({
    required this.selected,
    required this.trialDays,
    required this.busy,
    required this.onBuy,
  });

  final StoreOffer? selected;
  final int Function(StoreOffer offer) trialDays;
  final bool busy;
  final ValueChanged<StoreOffer> onBuy;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final o = selected;
    final trial = o?.trial != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (o != null && trial) ...[
          Text(
            l.paywallTrialDisclosure(
              DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
                  .format(DateTime.now().add(Duration(days: trialDays(o)))),
              o.priceString,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: BcSpace.md),
        ] else if (o != null && o.product.period != null) ...[
          Text(l.paywallRenewNote, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: BcSpace.md),
        ],
        FilledButton(
          onPressed: o == null || busy ? null : () => onBuy(o),
          child: Text(
            trial
                ? l.paywallStartTrial(trialDays(o!))
                : o?.product.period == null && o != null
                ? l.commonContinue
                : l.paywallSubscribe,
          ),
        ),
        const SizedBox(height: BcSpace.sm),
        // 청약철회 제한은 결제 전에 알려야 효력이 있다 (전자상거래법 제17조 제2항 단서).
        Text(
          l.paywallWithdrawNote,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
      ],
    );
  }
}
