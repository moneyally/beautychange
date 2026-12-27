import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 지금 살 수 있는 그림 묶음 (적은 것부터). AI 가 없거나 스토어가 아무것도 안 주면 빈 목록 →
/// 사는 버튼을 숨긴다 (눌러도 아무 일 없는 버튼 금지).
final FutureProvider<List<StoreOffer>> creditOffersProvider =
    FutureProvider.autoDispose<List<StoreOffer>>((ref) async {
      refreshOnReturn(ref);
      if (ref.watch(aiApiProvider) == null) return const [];
      try {
        final all = await ref.watch(billingServiceProvider).offers();
        return [
          for (final o in all)
            if (o.product.credits > 0) o,
        ]..sort((a, b) => a.product.credits.compareTo(b.product.credits));
      } on Object {
        return const [];
      }
    });

/// 결제 뒤 그림이 들어왔는지 다시 볼 간격·횟수. 서버 웹훅은 보통 5~60초 걸린다 (RevenueCat 문서, ADR 0025).
final creditRefreshProvider = Provider<({Duration every, int times})>(
  (ref) => (every: const Duration(seconds: 3), times: 20),
);

/// 남은 그림 나눠 보기 (GET /v1/me, ADR 0076). 판을 열 때마다 새로 읽는다.
final FutureProvider<AiWallet> aiWalletProvider = FutureProvider.autoDispose<AiWallet>((ref) async {
  final api = ref.watch(aiApiProvider);
  if (api == null) throw const AiApiException('ai_unavailable');
  return (await api.me()).wallet;
});

/// 다시 채워지는 날 ('1월 27일').
String picturesDate(AppLocalizations l, DateTime at) => DateFormat.MMMd(l.localeName).format(at);

/// 남은 그림 판 (오른쪽 위 알약을 누르면, ADR 0076): 구독 몫·산 것을 나눠 보이고, 그 아래 묶음.
/// 묶음을 고르면 [buyCredits]. 결제창을 갑자기 띄우지 않는다 — 사용자가 연 판 안에서만 판다.
Future<void> showPicturesSheet(BuildContext context, WidgetRef ref) async {
  final offers = await ref.read(creditOffersProvider.future);
  AiWallet? wallet;
  try {
    wallet = await ref.read(aiWalletProvider.future);
  } on Object {
    final credits = ref.read(aiCreditsProvider).value;
    wallet = credits == null ? null : AiWallet(bought: credits);
  }
  if (!context.mounted || wallet == null) return;
  final w = wallet;
  final pro = ref.read(entitlementsProvider).isPro;
  final pick = await showModalBottomSheet<StoreOffer>(
    // 떠 있는 탭 알약 위로 (ADR 0074).
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => _PicturesSheet(
      wallet: w,
      offers: offers,
      pro: pro,
      onPro: () {
        Navigator.pop(sheet);
        unawaited(context.push(Routes.paywallFor(EvTrigger.creditsEmpty)));
      },
    ),
  );
  if (pick == null || !context.mounted) return;
  await buyCredits(context, ref, pick);
}

class _PicturesSheet extends StatelessWidget {
  const new({required this.wallet, required this.offers, required this.pro, required this.onPro});

  final AiWallet wallet;
  final List<StoreOffer> offers;
  final bool pro;
  final VoidCallback onPro;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final p = BcTheme.of(context);
    final ends = wallet.periodEndsAt;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.lg),
        child: Column(
          key: const ValueKey('pictures.sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.picturesSheetTitle(wallet.total), style: text.titleLarge),
            const SizedBox(height: BcSpace.md),
            if (wallet.hasPeriod)
              _Row(
                id: 'pictures.period',
                label: l.picturesPeriodLabel,
                value: l.picturesPeriodValue(wallet.periodLeft, wallet.periodTotal),
                note: ends == null
                    ? null
                    : l.picturesPeriodRefill(picturesDate(l, ends), wallet.periodTotal),
              )
            else if (!pro)
              Row(
                children: [
                  Expanded(child: Text(l.picturesProLabel, style: text.bodyLarge)),
                  TextButton.icon(
                    key: const ValueKey('pictures.pro'),
                    onPressed: onPro,
                    style: TextButton.styleFrom(foregroundColor: p.textPrimary),
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right_rounded),
                    label: Text(l.picturesProButton),
                  ),
                ],
              ),
            _Row(
              id: 'pictures.bought',
              label: l.picturesBoughtLabel,
              value: l.picturesBoughtValue(wallet.bought),
              note: l.picturesBoughtNote,
            ),
            if (offers.isNotEmpty) ...[
              Divider(height: BcSpace.xl, color: p.glassEdge),
              for (final o in offers)
                Padding(
                  padding: const EdgeInsets.only(bottom: BcSpace.xs),
                  child: PicturesPackButton(
                    key: ValueKey('credits.buy.${o.product.id}'),
                    offer: o,
                    onTap: () => Navigator.pop(context, o),
                  ),
                ),
            ],
            const SizedBox(height: BcSpace.sm),
            Text(l.picturesTalkFree, style: text.bodySmall?.copyWith(color: p.textSecondary)),
          ],
        ),
      ),
    );
  }
}

/// 묶음 하나 사는 단추: 왼쪽 '그림 N장', 오른쪽 스토어가 준 가격 글자 그대로 (CLAUDE.md 5장).
/// 남은 그림 판과 다 떨어짐 카드가 같이 쓴다 (같은 동작은 어디서나 같은 모양).
class PicturesPackButton extends StatelessWidget {
  const new({super.key, required this.offer, required this.onTap});

  final StoreOffer offer;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: p.textPrimary,
        minimumSize: const Size.fromHeight(BcSize.touchTarget + BcSpace.xs),
        padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg),
        side: BorderSide(color: p.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(BcRadius.lg)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(l.creditPackLabel(offer.product.credits), style: text.bodyLarge)),
          Text(offer.priceString, style: text.titleMedium),
        ],
      ),
    );
  }
}

/// 판의 한 줄: 이름 · 수 (+ 아래 회색 설명).
class _Row extends StatelessWidget {
  const new({required this.id, required this.label, required this.value, this.note});

  final String id;
  final String label;
  final String value;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final p = BcTheme.of(context);
    return Padding(
      key: ValueKey(id),
      padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(child: Text(label, style: text.bodyLarge)),
              const SizedBox(width: BcSpace.sm),
              Text(value, style: text.titleMedium),
            ],
          ),
          if (note case final n?) Text(n, style: text.bodySmall?.copyWith(color: p.textSecondary)),
        ],
      ),
    );
  }
}

/// 크레딧 사기: 서버 사용자 id 로 결제 사용자를 묶고(못 묶으면 팔지 않음) → 스토어 결제 →
/// 웹훅이 원장에 넣을 때까지 잠깐 기다리며 잔액을 다시 본다. 앱이 크레딧을 직접 만들지 않는다 (ADR 0025).
Future<void> buyCredits(BuildContext context, WidgetRef ref, StoreOffer offer) async {
  final api = ref.read(aiApiProvider);
  if (api == null) return;
  final l = AppLocalizations.of(context);
  final messenger = ScaffoldMessenger.of(context);
  // 새 소식이 앞 알림 뒤에 줄 서지 않게 (결제했어요 → 들어왔어요).
  void toast(String text) => messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  final billing = ref.read(billingServiceProvider);
  final refresh = ref.read(creditRefreshProvider);
  // 기다리는 사이 화면을 떠나도 잔액은 새로 읽게 (위젯 ref 는 화면과 같이 사라진다).
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final user = await api.userId();
    if (!await billing.identify(user)) return toast(l.creditBuyFailedToast);
  } on AiApiException {
    return toast(l.creditBuyFailedToast);
  }
  int? before;
  try {
    before = await api.credits();
  } on AiApiException {
    before = null;
  }
  switch (await billing.purchase(offer)) {
    case PurchaseCancelled():
      return;
    case PurchasePending():
      return toast(l.purchaseWaiting);
    case PurchaseFailed():
      return toast(l.creditBuyFailedToast);
    case Purchased():
      toast(l.creditBuyPendingToast);
  }
  for (var i = 0; i < refresh.times; i++) {
    await Future<void>.delayed(refresh.every);
    try {
      final now = await api.credits();
      if (before == null || now > before) {
        container.invalidate(aiCreditsProvider);
        return toast(l.creditBuyDoneToast);
      }
    } on AiApiException {
      // 잠깐 안 되면 다음에 다시 본다.
    }
  }
  // 늦어도 서버가 넣으면 다음에 열 때 보인다.
  container.invalidate(aiCreditsProvider);
}
