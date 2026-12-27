import 'dart:async';

import 'package:beautychange/core/billing/billing_service.dart';
import 'package:beautychange/core/billing/entitlements_notifier.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 지금 살 수 있는 크레딧 묶음 (적은 것부터). AI 가 없거나 스토어가 아무것도 안 주면 빈 목록 →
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

/// 결제 뒤 크레딧이 들어왔는지 다시 볼 간격·횟수. 서버 웹훅은 보통 5~60초 걸린다 (RevenueCat 문서, ADR 0025).
final creditRefreshProvider = Provider<({Duration every, int times})>(
  (ref) => (every: const Duration(seconds: 3), times: 20),
);

/// 크레딧 사는 시트. 고르면 [buyCredits].
Future<void> showCreditShop(BuildContext context, WidgetRef ref) async {
  final offers = await ref.read(creditOffersProvider.future);
  if (!context.mounted || offers.isEmpty) return;
  final l = AppLocalizations.of(context);
  final pick = await showModalBottomSheet<StoreOffer>(
    // 떠 있는 탭 알약 위로 (ADR 0074).
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(BcSpace.lg, 0, BcSpace.lg, BcSpace.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(l.creditShopTitle, style: Theme.of(sheet).textTheme.titleLarge),
            const SizedBox(height: BcSpace.xs),
            Text(l.creditShopBody, style: Theme.of(sheet).textTheme.bodyMedium),
            const SizedBox(height: BcSpace.md),
            for (final o in offers)
              ListTile(
                key: ValueKey('credits.buy.${o.product.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(l.creditPackLabel(o.product.credits)),
                // 가격은 스토어가 준 현지화 문자열만 (CLAUDE.md 5장).
                trailing: Text(o.priceString, style: Theme.of(sheet).textTheme.titleMedium),
                onTap: () => Navigator.pop(sheet, o),
              ),
          ],
        ),
      ),
    ),
  );
  if (pick == null || !context.mounted) return;
  await buyCredits(context, ref, pick);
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
