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
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/core/settings/app_settings.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/features/camera/fx/face_fx_thumb.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

/// PRO 결제 화면 (설계서 11장).
///
/// 가격은 스토어가 준 현지화 문자열만 쓴다. 무료 체험이 있으면 끝나는 날짜와 결제 금액을
/// 버튼 바로 위에 적는다 (App Store 3.1.2, Google Play 구독 정책).
class PaywallPage extends ConsumerStatefulWidget {
  const new({required this.trigger, this.plus = false, super.key});

  final EvTrigger trigger;

  /// PRO+ 칸을 먼저 골라 둔다 (PRO 를 쓰다 다 썼을 때, ADR 0077).
  final bool plus;

  @override
  ConsumerState<PaywallPage> createState() => _PaywallPageState();
}

class _PaywallPageState extends ConsumerState<PaywallPage> {
  String? _selectedId;
  bool _busy = false;
  late bool _plus = widget.plus;

  @override
  void initState() {
    super.initState();
    ref.read(analyticsProvider).paywallView(trigger: widget.trigger);
  }

  /// PRO 이용 권한을 주는 구독·평생 상품 전부 (ADR 0077: 그림 묶음은 팔지 않는다).
  static List<StoreOffer> _all(List<StoreOffer> offers, RemoteConfigValues rc) => [
    for (final o in offers)
      if (o.product.entitlement == entitlementPro)
        if (o.product.remoteFlag != 'show_lifetime' || rc.showLifetime) o,
  ];

  /// 고른 칸(PRO / PRO+)의 상품만. 스토어가 PRO+ 를 안 주면 PRO 만.
  List<StoreOffer> _plans(List<StoreOffer> offers, RemoteConfigValues rc) {
    final all = _all(offers, rc);
    final plus = _plus && all.any((o) => o.product.tier == 'plus');
    return [
      for (final o in all)
        if ((o.product.tier == 'plus') == plus) o,
    ];
  }

  StoreOffer? _selected(List<StoreOffer> plans) {
    if (plans.isEmpty) return null;
    // PRO+ 칸에도 대표 상품(연간)과 같은 기간을 먼저 고른다 — 대표는 SSOT 에 하나뿐이라.
    final period = builtInProducts.where((p) => p.primary).firstOrNull?.period;
    return plans.where((o) => o.product.id == _selectedId).firstOrNull ??
        plans.where((o) => o.product.primary).firstOrNull ??
        plans.where((o) => o.product.period == period).firstOrNull ??
        plans.first;
  }

  /// 고른 이용권에 들어오는 AI 혜택 (서버가 주는 수 = 원격 설정, ADR 0030·0077): 기간마다 그림, 하루 말 횟수.
  /// AI 서버가 없는 빌드면 줄을 안 보인다 (주지 않는 것을 혜택으로 적지 않게). 0 이면 그 줄만 뺀다.
  List<String> _aiBenefits(AppLocalizations l, RemoteConfigValues rc, StoreOffer? plan) {
    if (plan == null || ref.read(aiApiProvider) == null) return const [];
    final plus = plan.product.tier == 'plus';
    final (pictures, weekly) = switch (plan.product.id) {
      Products.proWeekly => (rc.creditsWeekly, true),
      Products.proMonthly => (rc.creditsMonthly, false),
      Products.proYearly => (rc.creditsYearlyPerMonth, false),
      _ when plus => (rc.creditsPlusMonthly, false),
      _ => (0, false),
    };
    final chat = plus ? rc.chatDailyPlus : rc.chatDailyPro;
    return [
      if (pictures > 0 && weekly) l.paywallBenefitCreditsWeekly(pictures),
      if (pictures > 0 && !weekly) l.paywallBenefitCreditsMonthly(pictures),
      if (chat > 0) l.paywallBenefitChat(chat),
    ];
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
        // AI 를 한 번도 안 연 사람은 아직 출입증이 없다.
        await api.ensureDevice(birthYear: ref.read(appSettingsProvider).birthYear);
        await billing.identify(await api.userId());
      } on AiApiException {
        // 오프라인 등: PRO 가 된 뒤·앱에 돌아올 때 다시 묶는다 ([proLinkProvider]).
      }
    }
    final outcome = await billing.purchase(offer);
    if (!mounted) return;
    setState(() => _busy = false);
    switch (outcome) {
      case Purchased(:final entitlements):
        ref.read(entitlementsProvider.notifier).entitlements = entitlements;
        ref.invalidate(aiCreditsProvider);
        if (offer.trial != null) {
          analytics.trialStart(product: offer.product.id);
        } else {
          analytics.purchase(product: offer.product.id);
        }
        context.popOrHome(true);
      case PurchaseCancelled():
        break;
      case PurchasePending():
        messenger.showSnackBar(SnackBar(content: Text(l.purchaseWaiting)));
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

    // 결제 화면은 늘 어두운 판 (메이투 배치 참고, 오너 2026-12-21): 위에 PRO 얼굴 효과를 그린 사진 줄.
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
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: BcTopBar(
        clear: true,
        close: true,
        closeTooltip: l.commonClose,
        onClose: () => context.popOrHome(false),
      ),
      body: SafeArea(
        top: false,
        child: LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ListView(
                  padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
                  children: [
                    if (box.maxHeight >= _tallScreen) ...[
                      _ProEffects(height: box.maxHeight >= _roomyScreen ? 120 : 84),
                      const SizedBox(height: BcSpace.lg),
                    ],
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                      child: _title(context, l),
                    ),
                    const SizedBox(height: BcSpace.lg),
                    if (offers case AsyncData(:final value)
                        when _all(value, rc).any((o) => o.product.tier == 'plus'))
                      Padding(
                        padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.lg),
                        child: SegmentedButton<bool>(
                          key: const ValueKey('paywall.tier'),
                          showSelectedIcon: false,
                          segments: [
                            ButtonSegment(value: false, label: Text(l.paywallTierPro)),
                            ButtonSegment(value: true, label: Text(l.paywallTierPlus)),
                          ],
                          selected: {_plus},
                          onSelectionChanged: (v) => setState(() {
                            _plus = v.first;
                            _selectedId = null;
                          }),
                        ),
                      ),
                    for (final b in [
                      l.paywallBenefitTools(paywallEffects.length),
                      ..._aiBenefits(l, rc, switch (offers) {
                        AsyncData(:final value) => _selected(_plans(value, rc)),
                        _ => null,
                      }),
                    ])
                      Padding(
                        padding: const EdgeInsets.fromLTRB(BcSpace.xxl, 0, BcSpace.xxl, BcSpace.sm),
                        child: Row(
                          children: [
                            Icon(Icons.check, color: BcTheme.of(context).accentText),
                            const SizedBox(width: BcSpace.md),
                            Expanded(child: Text(b, style: theme.textTheme.bodyLarge)),
                          ],
                        ),
                      ),
                    const SizedBox(height: BcSpace.md),
                    ...switch (offers) {
                      AsyncData(:final value) when _plans(value, rc).isNotEmpty => [
                        for (final o in _plans(value, rc))
                          _PlanTile(
                            key: ValueKey('plan.${o.product.id}'),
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
                      _ => [
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
                          child: _Unavailable(onRetry: () => ref.invalidate(storeOffersProvider)),
                        ),
                      ],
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

  /// 이 높이보다 짧은 화면(작은 폰·가로 화면·큰 글씨)에서는 사진을 빼서 상품 목록이 첫 화면에 보이게 한다.
  static const _tallScreen = 760.0;

  /// 이보다 낮은 폰은 사진 줄을 낮춘다 (고른 이용권 칸이 결제 버튼에 가려지지 않게).
  static const _roomyScreen = 900.0;

  static Widget _title(BuildContext context, AppLocalizations l) => KeepWordsText(
    l.paywallTitle,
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
            padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.sm),
            decoration: BoxDecoration(
              color: selected ? p.surfaceRaised : p.surface,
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

/// 결제 화면에 보여 줄 것: PRO 얼굴 효과 전부.
final List<FaceEffectDef> paywallEffects = [
  for (final e in builtInFaceEffects)
    if (e.tier == ToolTier.pro) e,
];

/// PRO 얼굴 효과를 견본 얼굴에 실제로 그린 사진 줄. 옆으로 밀어 볼 수 있다.
class _ProEffects extends StatelessWidget {
  const new({required this.height});

  final double height;

  static const double _width = 96;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final label = Theme.of(context).textTheme.labelMedium;
    final line = MediaQuery.textScalerOf(context)
        .scale((label?.fontSize ?? 0) * (label?.height ?? 1));
    return SizedBox(
      key: const ValueKey('paywall.hero'),
      height: height + BcSpace.xs + line.ceilToDouble(),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.xxl),
        itemCount: paywallEffects.length,
        separatorBuilder: (_, _) => const SizedBox(width: BcSpace.xs),
        itemBuilder: (_, i) => SizedBox(
          width: _width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _width,
                height: height,
                child: ColoredBox(
                  color: p.surface,
                  child: FaceFxThumb(effect: paywallEffects[i]),
                ),
              ),
              const SizedBox(height: BcSpace.xs),
              Text(
                faceEffectLabel(l, paywallEffects[i].id),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: label,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
