import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_working.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// 한 단계.
enum AiRunStep { send, queue, work }

/// 소담 진행 줄 (ADR 0075, 오너가 보낸 클로드 앱 화면의 '명령 4개 실행함 >' 줄).
///
/// 한 줄: (네 점) (지금 하는 일 — 빛이 훑는다) · (걸린 시간) (>). 끝나면 점 대신 ✓·✕, 빛은 꺼진다.
/// 누르면 아래에서 시트가 올라온다 ([showAiRunSheet]): 단계·소담이 쓴 '지금 하는 일'·생각 요약·넣은 사진. 밀어 내리면 닫힌다.
/// 단계와 시간은 모두 [AiTurn] 의 실제 시각에서만 나온다. 소담이 한 줄·생각을 안 주면 그 칸은 없다.
class AiRunLine extends StatefulWidget {
  const new({super.key, required this.turn, this.answered = false});

  final AiTurn turn;

  /// 소담이 그림 없이 말로 답하고 끝났다 → '답했어요'.
  final bool answered;

  @override
  State<AiRunLine> createState() => _AiRunLineState();
}

/// 지금 단계 (끝났으면 null).
AiRunStep? aiRunCurrent(AiTurn t) {
  if (!t.active) return null;
  if (t.queuedAt == null) return AiRunStep.send;
  if (t.drawingAt == null) return AiRunStep.queue;
  return AiRunStep.work;
}

/// [a]~[b] 사이를 '12초' / '1분 4초' 로.
String aiRunElapsed(AppLocalizations l, DateTime? a, DateTime? b) {
  if (a == null || b == null) return '';
  final s = b.difference(a).inSeconds.clamp(0, 99 * 60);
  return s < 60 ? l.aiRunSeconds(s) : l.aiRunMinutes(s ~/ 60, s % 60);
}

/// 진행 줄 첫머리 글: 하는 중이면 소담이 쓴 마지막 한 줄 → 없으면 단계 이름, 끝났으면 결과.
String aiRunTitle(AppLocalizations l, AiTurn t, {bool answered = false}) {
  final step = aiRunCurrent(t);
  if (step != null && t.notes.isNotEmpty) return t.notes.last;
  return switch (step) {
    AiRunStep.send => l.aiRunSending,
    AiRunStep.queue => l.aiRunQueued,
    AiRunStep.work => t.agent ? l.aiRunThinking : l.aiRunDrawing,
    null => switch (t.status) {
      AiTurnStatus.done =>
        t.ask.isNotEmpty ? l.aiRunAsked : (answered ? l.aiRunAnswered : l.aiRunDone),
      AiTurnStatus.stopped => l.aiRunStopped,
      _ => l.aiRunFailed,
    },
  };
}

class _AiRunLineState extends State<AiRunLine> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(AiRunLine old) {
    super.didUpdateWidget(old);
    _sync();
  }

  /// 하는 동안만 1초마다 시간을 다시 그린다.
  void _sync() {
    if (widget.turn.active) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final t = widget.turn;
    final step = aiRunCurrent(t);
    final title = aiRunTitle(l, t, answered: widget.answered);
    final total = aiRunElapsed(l, t.sentAt, step == null ? t.endedAt : DateTime.now());
    final lead = step != null
        ? const BcWorkingDots(key: ValueKey('ai.run.dots'))
        : Icon(
            t.status == AiTurnStatus.done ? Icons.check_rounded : Icons.close_rounded,
            size: BcSize.backIcon,
            color: p.textSecondary,
          );
    return Semantics(
      button: true,
      label: '$title $total',
      hint: l.aiRunToggle,
      excludeSemantics: true,
      child: InkWell(
        key: ValueKey('ai.run.${t.id}'),
        borderRadius: BorderRadius.circular(BcRadius.sm),
        onTap: () => unawaited(showAiRunSheet(context, t.id, answered: widget.answered)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: BcSize.touchTarget),
          child: Row(
            children: [
              lead,
              const SizedBox(width: BcSpace.sm),
              Flexible(
                child: BcShimmer(
                  enabled: step != null,
                  child: Text(
                    title,
                    key: ValueKey('ai.run.title.${t.id}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: text.bodyMedium?.copyWith(color: p.textSecondary),
                  ),
                ),
              ),
              if (total.isNotEmpty)
                Text(' · $total', style: text.bodyMedium?.copyWith(color: p.textTertiary)),
              const SizedBox(width: BcSpace.xs),
              Icon(Icons.chevron_right_rounded, color: p.textTertiary),
            ],
          ),
        ),
      ),
    );
  }
}

/// 진행 시트: 아래에서 올라오고 손잡이를 밀어 내리면 닫힌다. 만드는 동안 열어 두면 그대로 따라 바뀐다.
Future<void> showAiRunSheet(BuildContext context, int turnId, {bool answered = false}) =>
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      // 안쪽 글을 끌어내려도 닫힌다 (손잡이만이 아니라). 가장 작아지면 틀이 닫는다.
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        maxChildSize: 0.92,
        builder: (_, scroll) => _RunSheet(turnId: turnId, answered: answered, scroll: scroll),
      ),
    );

class _RunSheet extends ConsumerStatefulWidget {
  const new({required this.turnId, required this.answered, required this.scroll});

  final int turnId;
  final bool answered;
  final ScrollController scroll;

  @override
  ConsumerState<_RunSheet> createState() => _RunSheetState();
}

class _RunSheetState extends ConsumerState<_RunSheet> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final p = BcTheme.of(context);
    final text = Theme.of(context).textTheme;
    final t = ref.watch(
      aiThreadProvider.select((all) => all.where((x) => x.id == widget.turnId).firstOrNull),
    );
    if (t == null) return ListView(controller: widget.scroll);
    final step = aiRunCurrent(t);
    final now = DateTime.now();
    final end = t.endedAt;
    if (step == null) _tick?.cancel();

    Widget stepRow(AiRunStep s, String label, DateTime? from, DateTime? to) {
      final doing = s == step;
      final done = !doing && to != null;
      final reached = from != null;
      return Padding(
        key: ValueKey('ai.run.step.${s.name}'),
        padding: const EdgeInsets.symmetric(vertical: BcSpace.xs),
        child: Row(
          children: [
            SizedBox.square(
              dimension: BcSize.backIcon,
              child: doing
                  ? const BcWorkingDots(size: BcSize.backIcon - BcSpace.xs)
                  : Icon(
                      done ? Icons.check_rounded : Icons.circle_outlined,
                      size: done ? BcSize.backIcon - BcSpace.xs : BcSpace.md,
                      color: reached ? p.textSecondary : p.textTertiary,
                    ),
            ),
            const SizedBox(width: BcSpace.md),
            Expanded(
              child: Text(
                label,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: text.bodyMedium?.copyWith(color: reached ? p.textPrimary : p.textTertiary),
              ),
            ),
            if (reached)
              Text(
                aiRunElapsed(l, from, to ?? (doing ? now : null)),
                style: text.labelMedium?.copyWith(
                  color: p.textTertiary,
                  fontWeight: FontWeight.w400,
                ),
              ),
          ],
        ),
      );
    }

    final thinking = t.thinking;
    return ListView(
      key: ValueKey('ai.run.sheet.${t.id}'),
      controller: widget.scroll,
      padding: const EdgeInsets.fromLTRB(BcSpace.xl, 0, BcSpace.xl, BcSpace.xxl),
      children: [
        Text(l.aiRunSheetTitle, style: text.titleLarge),
        const SizedBox(height: BcSpace.md),
        stepRow(AiRunStep.send, l.aiRunStepSend, t.sentAt, t.queuedAt ?? end),
        stepRow(AiRunStep.queue, l.aiRunStepQueue, t.queuedAt, t.drawingAt ?? end),
        stepRow(
          AiRunStep.work,
          t.agent ? l.aiRunStepWork : l.aiRunStepDraw,
          t.drawingAt,
          step == AiRunStep.work ? null : end,
        ),
        // 소담이 도구를 부를 때마다 쓴 '지금 하는 일' 한 줄 (ADR 0075). 없으면 칸도 없다.
        for (final (i, n) in t.notes.indexed)
          Padding(
            key: ValueKey('ai.run.note.$i'),
            padding: const EdgeInsets.only(left: BcSize.backIcon + BcSpace.md, top: BcSpace.xs),
            child: Text(n, style: text.bodyMedium?.copyWith(color: p.textSecondary)),
          ),
        if (thinking != null) ...[
          const SizedBox(height: BcSpace.xl),
          Text(l.aiRunThinkingTitle, style: text.titleSmall),
          const SizedBox(height: BcSpace.xs),
          Text(
            thinking,
            key: ValueKey('ai.run.thinking.${t.id}'),
            style: text.bodyMedium?.copyWith(color: p.textSecondary),
          ),
        ],
        if (t.photos.isNotEmpty) ...[
          const SizedBox(height: BcSpace.xl),
          Text(l.aiRunInput, style: text.titleSmall),
          const SizedBox(height: BcSpace.sm),
          Wrap(
            spacing: BcSpace.sm,
            runSpacing: BcSpace.sm,
            children: [
              for (final photo in t.photos)
                ClipRRect(
                  borderRadius: BorderRadius.circular(BcRadius.sm),
                  child: SizedBox.square(
                    dimension: BcSize.touchTarget + BcSpace.lg,
                    child: Image.file(
                      File(photo),
                      fit: BoxFit.cover,
                      cacheWidth: 160,
                      excludeFromSemantics: true,
                      errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
