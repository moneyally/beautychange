import 'dart:async';
import 'dart:io';

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/widgets/bc_working.dart';
import 'package:beautychange/features/ai/ai_thread.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

/// 한 단계.
enum AiRunStep { send, queue, draw }

/// AI 진행 줄 (ADR 0075, 오너가 보낸 클로드 코드 화면의 '실행 중 … >' 줄).
///
/// 첫 줄: (네 점) (지금 단계 — 빛이 훑는다) · (걸린 시간) (>). 끝나면 점 대신 ✓·✕, 빛은 꺼진다.
/// > 를 누르면 단계가 펼쳐진다: 보내기 → 차례 기다리기 → 그리기 (각 걸린 시간) · 서버(AI)가 쓴 한 줄들 · 넣은 사진.
/// 단계와 시간은 모두 [AiTurn] 의 실제 시각에서만 나온다. 서버가 한 줄을 안 주면 그 칸은 없다.
class AiRunLine extends StatefulWidget {
  const new({super.key, required this.turn});

  final AiTurn turn;

  @override
  State<AiRunLine> createState() => _AiRunLineState();
}

/// 지금 단계 (끝났으면 null).
AiRunStep? aiRunCurrent(AiTurn t) {
  if (!t.active) return null;
  if (t.queuedAt == null) return AiRunStep.send;
  if (t.drawingAt == null) return AiRunStep.queue;
  return AiRunStep.draw;
}

/// [a]~[b] 사이를 '12초' / '1분 4초' 로.
String aiRunElapsed(AppLocalizations l, DateTime? a, DateTime? b) {
  if (a == null || b == null) return '';
  final s = b.difference(a).inSeconds.clamp(0, 99 * 60);
  return s < 60 ? l.aiRunSeconds(s) : l.aiRunMinutes(s ~/ 60, s % 60);
}

class _AiRunLineState extends State<AiRunLine> {
  bool _open = false;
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
    final now = DateTime.now();
    final step = aiRunCurrent(t);
    final notes = t.notes;
    final title = switch (step) {
      // 서버(AI)가 쓴 마지막 한 줄이 있으면 그것이 지금 하는 일이다.
      _ when step != null && notes.isNotEmpty => notes.last,
      AiRunStep.send => l.aiRunSending,
      AiRunStep.queue => l.aiRunQueued,
      AiRunStep.draw => l.aiRunDrawing,
      null => switch (t.status) {
        AiTurnStatus.done => l.aiRunDone,
        AiTurnStatus.stopped => l.aiRunStopped,
        _ => l.aiRunFailed,
      },
    };
    final total = aiRunElapsed(l, t.sentAt, step == null ? t.endedAt : now);
    final lead = step != null
        ? const BcWorkingDots(key: ValueKey('ai.run.dots'))
        : Icon(
            t.status == AiTurnStatus.done ? Icons.check_rounded : Icons.close_rounded,
            size: BcSize.backIcon,
            color: p.textSecondary,
          );

    Widget stepRow(AiRunStep s, String label, DateTime? from, DateTime? to) {
      final done = to != null && (step == null || s.index < step.index);
      final doing = s == step;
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
                maxLines: 1,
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

    final end = t.endedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          expanded: _open,
          label: '$title $total',
          excludeSemantics: true,
          child: InkWell(
            key: ValueKey('ai.run.${t.id}'),
            borderRadius: BorderRadius.circular(BcRadius.sm),
            onTap: () => setState(() => _open = !_open),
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
                  Tooltip(
                    message: l.aiRunToggle,
                    child: AnimatedRotation(
                      turns: _open ? 0.25 : 0,
                      duration: BcMotion.fast,
                      child: Icon(Icons.chevron_right_rounded, color: p.textTertiary),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : BcMotion.fast,
          alignment: Alignment.topLeft,
          child: !_open
              ? const SizedBox(width: double.infinity)
              : Padding(
                  key: ValueKey('ai.run.steps.${t.id}'),
                  padding: const EdgeInsets.only(left: BcSpace.xs, bottom: BcSpace.sm),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      stepRow(AiRunStep.send, l.aiRunStepSend, t.sentAt, t.queuedAt ?? end),
                      stepRow(AiRunStep.queue, l.aiRunStepQueue, t.queuedAt, t.drawingAt ?? end),
                      stepRow(AiRunStep.draw, l.aiRunStepDraw, t.drawingAt, end),
                      // 서버(AI)가 단계마다 쓴 한 줄 (ADR 0075). 없으면 칸도 없다.
                      for (final (i, n) in notes.indexed)
                        Padding(
                          key: ValueKey('ai.run.note.$i'),
                          padding: const EdgeInsets.only(
                            left: BcSize.backIcon + BcSpace.md,
                            top: BcSpace.xs,
                          ),
                          child: Text(n, style: text.bodySmall),
                        ),
                      const SizedBox(height: BcSpace.sm),
                      Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(BcRadius.sm),
                            child: SizedBox.square(
                              dimension: BcSize.touchTarget,
                              child: Image.file(
                                File(t.photo),
                                fit: BoxFit.cover,
                                cacheWidth: 120,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) => ColoredBox(color: p.surface),
                              ),
                            ),
                          ),
                          const SizedBox(width: BcSpace.md),
                          Text(l.aiRunInput, style: text.labelMedium),
                        ],
                      ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }
}
