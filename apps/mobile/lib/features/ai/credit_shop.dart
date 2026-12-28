import 'dart:async';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// 남은 그림·오늘 말한 횟수·플랜 (GET /v1/me, ADR 0076·0077). 판·카드를 열 때마다 새로 읽는다.
final FutureProvider<AiWallet> aiWalletProvider = FutureProvider.autoDispose<AiWallet>((ref) async {
  refreshOnReturn(ref);
  final api = ref.watch(aiApiProvider);
  if (api == null) throw const AiApiException('ai_unavailable');
  return (await api.me()).wallet;
});

/// 다시 채워지는 날 ('1월 27일').
String picturesDate(AppLocalizations l, DateTime at) => DateFormat.MMMd(l.localeName).format(at);

/// 한 칸 위 플랜 결제 화면 (ADR 0077). 맨 위(PRO+)면 아무 일도 안 한다 — 단추를 안 보이게 하는 쪽이 부른다.
void openUpgrade(BuildContext context, AiTier now, {EvTrigger trigger = EvTrigger.creditsEmpty}) {
  final next = now.next;
  if (next == null) return;
  unawaited(context.push(Routes.paywallFor(trigger, plus: next == AiTier.plus)));
}

/// 위 플랜 단추 글자 ([PRO 보기] / [PRO+ 보기]). 맨 위면 null.
String? upgradeLabel(AppLocalizations l, AiTier now) => switch (now.next) {
  AiTier.pro => l.picturesProButton,
  AiTier.plus => l.picturesPlusButton,
  _ => null,
};

/// 남은 그림 판 (오른쪽 위 알약을 누르면, ADR 0076·0077): 구독 그림 남은/전체와 다시 채워지는 날, 받은 그림,
/// 오늘 소담과 말한 횟수, 그리고 한 칸 위 플랜. 결제창을 갑자기 띄우지 않는다 — 단추를 누를 때만.
Future<void> showPicturesSheet(BuildContext context, WidgetRef ref) async {
  AiWallet? wallet;
  try {
    wallet = await ref.read(aiWalletProvider.future);
  } on Object {
    final credits = ref.read(aiCreditsProvider).value;
    wallet = credits == null ? null : AiWallet(bought: credits);
  }
  if (!context.mounted || wallet == null) return;
  final w = wallet;
  await showModalBottomSheet<void>(
    // 떠 있는 탭 알약 위로 (ADR 0074).
    useRootNavigator: true,
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheet) => _PicturesSheet(
      wallet: w,
      onUpgrade: () {
        Navigator.pop(sheet);
        openUpgrade(context, w.tier);
      },
    ),
  );
}

class _PicturesSheet extends StatelessWidget {
  const new({required this.wallet, required this.onUpgrade});

  final AiWallet wallet;
  final VoidCallback onUpgrade;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = Theme.of(context).textTheme;
    final p = BcTheme.of(context);
    final ends = wallet.periodEndsAt;
    final up = upgradeLabel(l, wallet.tier);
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
              ),
            if (wallet.bought > 0 || !wallet.hasPeriod)
              _Row(
                id: 'pictures.bought',
                label: l.picturesBoughtLabel,
                value: l.picturesBoughtValue(wallet.bought),
                note: l.picturesBoughtNote,
              ),
            if ((wallet.chatUsed, wallet.chatLimit) case (final used?, final limit?))
              _Row(
                id: 'pictures.chat',
                label: l.picturesChatLabel,
                value: l.picturesChatValue(used, limit),
                note: l.picturesChatNote,
              ),
            if (up != null) ...[
              Divider(height: BcSpace.xl, color: p.glassEdge),
              Text(
                wallet.tier == AiTier.free ? l.picturesUpgradeFree : l.picturesUpgradePro,
                style: text.bodyMedium?.copyWith(color: p.textSecondary),
              ),
              const SizedBox(height: BcSpace.sm),
              FilledButton(
                key: const ValueKey('pictures.upgrade'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(BcSize.touchTarget + BcSpace.xs),
                ),
                onPressed: onUpgrade,
                child: Text(up),
              ),
            ],
          ],
        ),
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
