import 'dart:async';
import 'dart:io';

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_pressable.dart';
import 'package:beautychange/core/widgets/keep_words.dart';
import 'package:beautychange/features/ai/ai_copy.dart';
import 'package:beautychange/features/ai/ai_history.dart';
import 'package:beautychange/features/ai/ai_job_page.dart';
import 'package:beautychange/features/ai/ai_result_page.dart';
import 'package:beautychange/features/ai/ai_run_line.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/features/ai/prompt_copy.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// AI 탭의 대화: 내 말은 오른쪽 말풍선, 결과는 왼쪽 큰 사진. 새 말은 늘 아래에.
class AiThreadView extends ConsumerWidget {
  const new({super.key, required this.turns, required this.onEdit, required this.onAgain});

  final List<AiTurn> turns;

  /// 사진과 말을 입력창에 다시 넣기.
  final ValueChanged<AiTurn> onEdit;

  /// 같은 사진·같은 말로 한 번 더.
  final ValueChanged<AiTurn> onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(aiHistoryProvider);
    final busy = turns.any((t) => t.active);
    // 짧으면 위에서부터, 길면 맨 아래(새 말)에 붙는다.
    return Align(
      alignment: Alignment.topCenter,
      child: ListView.separated(
        key: const ValueKey('ai.thread'),
        reverse: true,
        shrinkWrap: true,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        padding: const EdgeInsets.fromLTRB(BcSpace.xl, BcSpace.sm, BcSpace.xl, BcSpace.xl),
        itemCount: turns.length,
        separatorBuilder: (_, _) => const SizedBox(height: BcSpace.xxl),
        itemBuilder: (_, i) {
          final turn = turns[turns.length - 1 - i];
          return Column(
            key: ValueKey('ai.turn.${turn.id}'),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _Mine(turn: turn, onEdit: () => onEdit(turn)),
              const SizedBox(height: BcSpace.lg),
              _Answer(
                turn: turn,
                result: aiTurnResult(turn, history),
                last: i == 0,
                onAgain: busy ? null : () => onAgain(turn),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 내가 보낸 사진과 말.
class _Mine extends StatelessWidget {
  const new({required this.turn, required this.onEdit});

  final AiTurn turn;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(BcRadius.lg),
          child: SizedBox(
            width: BcSize.threadPhotoW,
            height: BcSize.threadPhotoH,
            child: Image.file(
              File(turn.photo),
              fit: BoxFit.cover,
              cacheWidth: 400,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => ColoredBox(
                color: p.surface,
                child: Icon(Icons.image_outlined, color: p.textTertiary),
              ),
            ),
          ),
        ),
        const SizedBox(height: BcSpace.sm),
        Padding(
          padding: const EdgeInsets.only(left: BcSpace.huge),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surfaceSelected,
              borderRadius: BorderRadius.circular(BcRadius.xl),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: BcSpace.lg, vertical: BcSpace.md),
              child: KeepWordsText(turn.prompt, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            PromptCopyButton(key: ValueKey('ai.turn.copy.${turn.id}'), text: turn.prompt),
            _Tiny(
              id: 'ai.turn.edit.${turn.id}',
              tip: l.aiThreadEdit,
              icon: Icons.edit_outlined,
              onTap: onEdit,
            ),
          ],
        ),
      ],
    );
  }
}

/// 결과·만드는 중·안 됐을 때.
class _Answer extends ConsumerWidget {
  const new({required this.turn, required this.result, required this.last, required this.onAgain});

  final AiTurn turn;
  final String? result;
  final bool last;
  final VoidCallback? onAgain;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    if (turn.active) {
      // 대화창 안에서 바로 (오너 2026-12-27 'ChatGPT 처럼, 우리 물결로'): 진행 줄 + 물결 칸.
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(liveRegion: true, child: AiRunLine(turn: turn)),
          ClipRRect(
            borderRadius: BorderRadius.circular(BcRadius.xl),
            child: SizedBox(
              width: BcSize.threadMakingW,
              height: BcSize.threadMakingH,
              child: _Changing(photo: turn.photo),
            ),
          ),
        ],
      );
    }
    final shot = result;
    if (shot != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AiRunLine(turn: turn),
          Semantics(
            button: true,
            label: l.aiPromptExpand,
            child: BcPressable(
              child: GestureDetector(
                key: ValueKey('ai.turn.open.${turn.id}'),
                onTap: () => unawaited(context.push(Routes.aiResultWith(turn.jobId!))),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    // 다음 단추·입력창이 같이 보이게 화면의 절반까지만.
                    maxHeight: MediaQuery.sizeOf(context).height * 0.5,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(BcRadius.xl),
                    child: Image.file(
                      File(shot),
                      fit: BoxFit.contain,
                      cacheWidth: 1080,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => SizedBox(
                        width: BcSize.threadMakingW,
                        height: BcSize.threadMakingH,
                        child: ColoredBox(color: p.surface),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: BcSpace.sm),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton(
                key: ValueKey('ai.turn.save.${turn.id}'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size(BcSize.touchTarget + BcSpace.lg, BcSize.composerButton),
                  padding: const EdgeInsets.symmetric(horizontal: BcSpace.xl),
                ),
                onPressed: () => unawaited(saveAiResult(context, ref, shot)),
                child: Text(l.commonSave),
              ),
              const SizedBox(width: BcSpace.xs),
              _Tiny(
                id: 'ai.turn.share.${turn.id}',
                tip: l.aiShareButton,
                icon: Icons.ios_share_rounded,
                onTap: () => unawaited(shareAiResult(context, ref, shot)),
              ),
              _Tiny(
                id: 'ai.turn.again.${turn.id}',
                tip: l.aiRegenerate,
                icon: Icons.refresh_rounded,
                onTap: onAgain,
              ),
            ],
          ),
          if (last) KeepWordsText(l.aiThreadNext, style: text.bodySmall),
        ],
      );
    }
    final why = switch (turn.status) {
      AiTurnStatus.stopped => turn.refunded ? l.aiStoppedRefund : l.aiStoppedSpent,
      AiTurnStatus.blocked => l.aiBlockedSafety,
      _ when turn.problem != null => aiProblemText(l, turn.problem!),
      // 다 됐는데 사진이 없다 = 신고해서 숨긴 결과.
      AiTurnStatus.done => l.aiReportDoneToast,
      _ => l.aiFailed,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        AiRunLine(turn: turn),
        KeepWordsText(why, style: text.bodyMedium),
        const SizedBox(height: BcSpace.sm),
        OutlinedButton.icon(
          key: ValueKey('ai.turn.again.${turn.id}'),
          onPressed: onAgain,
          icon: const Icon(Icons.refresh_rounded),
          label: Text(l.aiRegenerate),
        ),
      ],
    );
  }
}

/// 만드는 중: 내 사진이 흐릿하게 녹아 있고 그 위로 바탕색 막 + 반짝이는 모양들.
/// 흐림은 아주 작게 풀어 키운 것이라 따로 계산하지 않는다 (발열).
class _Changing extends StatelessWidget {
  const new({required this.photo});

  final String photo;

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      Image.file(
        File(photo),
        fit: BoxFit.cover,
        cacheWidth: 14,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      ),
      AiWorkingVisual(veil: BcTheme.of(context).canvas.withValues(alpha: 0.6)),
    ],
  );
}

/// 말·결과 밑의 작은 선 아이콘 (닿는 곳은 48).
class _Tiny extends StatelessWidget {
  const new({required this.id, required this.tip, required this.icon, required this.onTap});

  final String id;
  final String tip;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => IconButton(
    key: ValueKey(id),
    tooltip: tip,
    iconSize: BcSpace.xl,
    color: BcTheme.of(context).textSecondary,
    onPressed: onTap,
    icon: Icon(icon),
  );
}
