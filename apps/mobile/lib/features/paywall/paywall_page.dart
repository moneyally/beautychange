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
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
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

  /// 고른 이용권에 기간마다 들어오는 AI 크레딧 (서버가 주는 수 = 원격 설정, ADR 0030).
  /// AI 서버가 없는 빌드, 평생 이용권, 0개면 줄을 안 보인다 (주지 않는 것을 혜택으로 적지 않게).
  String? _creditsBenefit(AppLocalizations l, RemoteConfigValues rc, StoreOffer? plan) {
    if (plan == null || ref.read(aiApiProvider) == null) return null;
    final (n, weekly) = switch (plan.product.id) {
      Products.proWeekly => (rc.creditsWeekly, true),
      Products.proMonthly => (rc.creditsMonthly, false),
      Products.proYearly => (rc.creditsYearlyPerMonth, false),
      _ => (0, false),
    };
    if (n <= 0) return null;
    return weekly ? l.paywallBenefitCreditsWeekly(n) : l.paywallBenefitCreditsMonthly(n);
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
    final billing = ref.read(billingServiceProvider);
    // 서버가 있는 빌드면 결제 사용자를 서버 사용자 id 로 먼저 묶는다 → 웹훅이 PRO 상태를 우리 사용자에 바로 적는다
    // (ADR 0025·0029). 못 묶어도 PRO 는 스토어가 주는 것이라 결제는 그대로 진행.
    final api = ref.read(aiApiProvider);
    if (api != null) {
      try {
        await billing.identify(await api.userId());
      } on AiApiException {
        // 오프라인 등: 다음 로그인·크레딧 구매 때 다시 묶는다 (RevenueCat 이 익명 구매를 옮겨 준다).
      }
    }
    final outcome = await billing.purchase(offer);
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
    final rc = ref.watch(remoteConfigProvider);
    final offers = ref.watch(storeOffersProvider);

    // 결제 화면은 늘 어두운 판 (메이투 배치 참고, 오너 2026-12-21): 위 사진이 아래로 까맣게 녹아든다.
    return Theme(
      data: buildTheme(Brightness.dark),
      child: Builder(builder: (context) => _scaffold(context, l, rc, offers)),
    );
  }

  Widget _scaffold(
    BuildContext context,
    AppLocalizations l,
    RemoteConfigValues rc,
    AsyncValue<List<StoreOffer>> offers,
  ) {
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        leading: IconButton(
          tooltip: l.commonClose,
          icon: const Icon(Icons.close),
          onPressed: () => context.popOrHome(false),
        ),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: Stack(
                  children: [
                    // 위 사진은 목록 뒤에 깔고, 제목이 사진 아랫단(까맣게 녹는 곳)에 겹치게 한다 —
                    // 자리를 아껴 상품이 첫 화면에 보이게.
                    if (box.maxHeight >= _tallScreen)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: _heroHeight(box),
                        child: _Hero(canvas: p.canvas),
                      ),
                    ListView(
                      padding: EdgeInsets.only(
                        top: box.maxHeight >= _tallScreen
                            ? _heroHeight(box) * _titleOverlap
                            : MediaQuery.paddingOf(context).top + BcSize.touchTarget,
                      ),
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                          child: _title(context, l),
                        ),
                        const SizedBox(height: BcSpace.lg),
                        for (final b in [
                          l.paywallBenefitTools,
                          l.paywallBenefitFullSize,
                          ?_creditsBenefit(l, rc, switch (offers) {
                            AsyncData(:final value) => _selected(_plans(value, rc)),
                            _ => null,
                          }),
                        ])
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              BcSpace.xxl,
                              0,
                              BcSpace.xxl,
                              BcSpace.md,
                            ),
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
                                key: ValueKey('plan.${o.product.id}'),
                                offer: o,
                                selected: o == _selected(_plans(value, rc)),
                                onTap: () => setState(() => _selectedId = o.product.id),
                                trialDays: o.trial == null
                                    ? null
                                    : _trialDays(o.trial, rc.trialDays),
                              ),
                          ],
                          AsyncLoading() => const [
                            Padding(
                              padding: EdgeInsets.all(BcSpace.xxl),
                              child: Center(child: CircularProgressIndicator()),
                            ),
                          ],
                          _ => [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                              child: _Unavailable(
                                onRetry: () => ref.invalidate(storeOffersProvider),
                              ),
                            ),
                          ],
                        },
                      ],
                    ),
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
                          minorNote: ref.watch(appSettingsProvider).mayBeMinor(DateTime.now()),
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

  /// 위 사진이 차지하는 화면 높이 비율 (가로보다 길어지지는 않는다).
  static const _heroShare = 0.36;

  /// 사진 높이 중 제목 위까지의 몫 (나머지는 제목·혜택과 겹친다).
  static const _titleOverlap = 0.3;

  static double _heroHeight(BoxConstraints box) =>
      (box.maxHeight * _heroShare).clamp(0, box.maxWidth);

  /// 이 높이보다 짧은 화면(작은 폰·가로 화면·큰 글씨)에서는 사진을 빼서 상품 목록이 첫 화면에 보이게 한다.
  static const _tallScreen = 760.0;

  static Widget _title(BuildContext context, AppLocalizations l) => KeepWordsText(
    l.paywallTitle,
    textAlign: TextAlign.center,
    style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
  );

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.inAppBrowserView);
}

class _PlanTile extends StatelessWidget {
  const new({
    super.key,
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
      padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.sm),
      child: Semantics(
        selected: selected,
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(BcRadius.lg),
          // 고른 칸이 바뀔 때 색·테두리가 스며들게 (설계서 8장).
          child: AnimatedContainer(
            duration: BcMotion.fast,
            padding: const EdgeInsets.all(BcSpace.lg),
            decoration: BoxDecoration(
              color: p.surface,
              gradient: selected
                  ? LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [p.accentSoft, p.surface],
                    )
                  : null,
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
    this.minorNote = false,
  });

  /// 미성년일 수 있는 사용자에게 보호자 동의 없는 결제는 취소할 수 있다고 알린다.
  final bool minorNote;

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
          KeepWordsText(
            l.paywallTrialDisclosure(
              DateFormat.yMMMd(Localizations.localeOf(context).toLanguageTag())
                  .format(DateTime.now().add(Duration(days: trialDays(o)))),
              o.priceString,
            ),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: BcSpace.md),
        ] else if (o != null && o.product.period != null) ...[
          KeepWordsText(l.paywallRenewNote, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: BcSpace.md),
        ],
        FilledButton(
          style: FilledButton.styleFrom(
            shape: const StadiumBorder(),
            minimumSize: const Size.fromHeight(BcSize.touchTarget + BcSpace.sm),
          ),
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
        KeepWordsText(
          l.paywallWithdrawNote,
          style: Theme.of(context).textTheme.bodySmall,
          textAlign: TextAlign.center,
        ),
        // 미성년자 취소권은 계약 전에 알려야 한다 (전자상거래법 제13조, 공정위 과태료 사례). 민법 제5조.
        if (minorNote) ...[
          const SizedBox(height: BcSpace.xs),
          KeepWordsText(
            l.paywallMinorNote,
            key: const ValueKey('paywall.minorNote'),
            style: Theme.of(context).textTheme.bodySmall,
            textAlign: TextAlign.center,
          ),
        ],
      ],
    );
  }
}

/// 위 사진: 아래쪽이 화면 바탕색으로 녹아들어 제목·혜택이 그 위에 바로 이어진다.
class _Hero extends StatelessWidget {
  const new({required this.canvas});

  final Color canvas;

  static const asset = 'assets/brand/paywall_hero.webp';

  @override
  Widget build(BuildContext context) {
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (_, box) => Image.asset(
            asset,
            key: const ValueKey('paywall.hero'),
            fit: BoxFit.cover,
            alignment: Alignment.topCenter,
            cacheWidth: (box.maxWidth * dpr).round(),
            excludeFromSemantics: true,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              stops: const [0.35, 0.95],
              colors: [canvas.withValues(alpha: 0), canvas],
            ),
          ),
        ),
      ],
    );
  }
}
