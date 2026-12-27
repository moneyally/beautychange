import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/core/widgets/bc_app_mark.dart';
import 'package:beautychange/core/widgets/bc_top_bar.dart';
import 'package:beautychange/features/ai/ai_api.dart';
import 'package:beautychange/features/ai/ai_state.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// 만드는 동안 보는 화면. 격자가 물결처럼 빛나고 안개가 천천히 흐른다.
///
/// 2초마다 상태를 묻고, 다 되면 결과를 받아 보관함에 넣은 뒤 결과 화면으로 바꾼다.
/// 화면을 나가도 서버는 계속 만들고, 보관함을 열면 이어서 받는다.
class AiJobPage extends ConsumerStatefulWidget {
  const new({super.key, required this.jobId, this.fromHistory = false, this.idSpec});

  final String jobId;

  /// 보관함에서 열었는지. 실패 뒤 [다시 만들기]가 갈 곳이 달라진다.
  final bool fromHistory;

  /// 결과를 맞출 증명사진 규격. 결과 화면으로 넘긴다.
  final String? idSpec;

  /// 상태를 묻는 간격.
  static const poll = Duration(seconds: 2);

  /// 이만큼 지나면 '몇 분 걸려요' 안내를 더한다.
  static const longAfter = Duration(seconds: 25);

  @override
  ConsumerState<AiJobPage> createState() => _AiJobPageState();
}

class _AiJobPageState extends ConsumerState<AiJobPage> {
  Timer? _timer;
  final _started = DateTime.now();
  String? _templateId;
  String? _failure;
  bool _checking = false;
  bool _stopping = false;
  int _polls = 0;

  /// 물어본 횟수로 잰다 (벽시계는 시험에서 멈추지 않는다).
  bool get _long => AiJobPage.poll * _polls >= AiJobPage.longAfter;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(AiJobPage.poll, (_) => unawaited(_check()));
    unawaited(_check());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_checking || _failure != null) return;
    if (ref.read(aiApiProvider) == null) return;
    _checking = true;
    try {
      final entry = await ref
          .read(aiJobsProvider)
          .collect(
            widget.jobId,
            seen: (job) {
              // 멈추는 중이면 '실패'로 읽지 않는다 (멈춤도 서버에선 끝난 작업이다).
              if (!mounted || _stopping) return false;
              setState(() {
                _templateId = job.template;
                _polls++;
              });
              return true;
            },
          );
      if (!mounted || entry == null) return;
      _timer?.cancel();
      final ms = DateTime.now().difference(_started).inMilliseconds;
      final analytics = ref.read(analyticsProvider);
      if (entry.status == 'done') {
        analytics.aiJobSuccess(typeValue: entry.template, latencyMs: ms);
        context.pushReplacement(Routes.aiResultWith(widget.jobId, idSpec: widget.idSpec));
      } else {
        analytics.aiJobFail(
          typeValue: entry.template,
          latencyMs: ms,
          reason: entry.status == 'blocked' ? EvReason.safety : EvReason.server,
        );
        setState(() => _failure = entry.status);
      }
    } on AiApiException {
      // 잠깐 끊김은 다음 차례에 다시 묻는다.
    } finally {
      _checking = false;
    }
  }

  /// 멈추기: 서버도 멈추고 앞 화면으로 (넣은 사진·말은 그대로 있다). 그 사이 다 됐으면 결과로.
  Future<void> _stop() async {
    if (_stopping) return;
    final l = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _stopping = true);
    try {
      final job = await ref.read(aiJobsProvider).stop(widget.jobId);
      if (!mounted) return;
      if (job.status == 'done') {
        setState(() => _stopping = false);
        await _check();
        return;
      }
      _timer?.cancel();
      messenger.showSnackBar(
        SnackBar(content: Text(job.refunded ? l.aiStoppedRefund : l.aiStoppedSpent)),
      );
      context.popOrHome();
    } on AiApiException {
      if (!mounted) return;
      setState(() => _stopping = false);
      messenger.showSnackBar(SnackBar(content: Text(l.aiStopFailedToast)));
    }
  }

  /// 템플릿 화면에서 왔으면 뒤로(넣은 사진·말이 그대로 있다). 보관함에서 왔으면 그 템플릿을 새로 연다.
  /// 목록 밖 템플릿(말로 고치기·지우기)은 AI 탭에서 다시 한다.
  void _retry() {
    final to = _templateId == null ? null : aiRetryLocation(_templateId!);
    if (!widget.fromHistory || to == null) return context.popOrHome();
    if (to == Routes.ai) {
      context.go(to);
    } else {
      context.pushReplacement(to);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final p = BcTheme.of(context);
    final failed = _failure;
    return Scaffold(
      appBar: BcTopBar(title: _templateId == null ? '' : aiTemplateLabel(l, _templateId!)),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(BcSpace.xxl),
          // 글씨를 아주 크게 쓰는 작은 폰에서는 아래 글·단추만 넘겨 본다 (그림이 먼저 줄어든다).
          child: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                Expanded(
                  child: failed == null
                      ? const AiWorkingVisual()
                      : Center(
                          child: Icon(
                            Icons.image_not_supported_outlined,
                            size: BcSize.roundButton,
                            color: p.textTertiary,
                          ),
                        ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.75),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const SizedBox(height: BcSpace.xl),
                        Text(
                          switch (failed) {
                            null => l.aiWorking,
                            'blocked' => l.aiBlockedSafety,
                            'expired' => l.aiExpired,
                            'missing' => l.aiMissing,
                            _ => l.aiFailed,
                          },
                          textAlign: TextAlign.center,
                          style: theme.textTheme.titleMedium,
                        ),
                        if (failed == null && _long) ...[
                          const SizedBox(height: BcSpace.sm),
                          Text(
                            l.aiWorkingLong,
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(color: p.textSecondary),
                          ),
                        ],
                        if (failed == null) ...[
                          const SizedBox(height: BcSpace.lg),
                          Center(
                            child: OutlinedButton.icon(
                              key: const ValueKey('ai.job.stop'),
                              onPressed: _stopping ? null : () => unawaited(_stop()),
                              icon: const Icon(Icons.stop_rounded),
                              label: Text(l.aiStopButton),
                            ),
                          ),
                        ],
                        if (failed != null) ...[
                          const SizedBox(height: BcSpace.lg),
                          Center(
                            child: FilledButton(
                              key: const ValueKey('ai.job.retry'),
                              onPressed: _retry,
                              child: Text(l.aiRegenerate),
                            ),
                          ),
                        ],
                      ],
                    ),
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

/// 만드는 중 그림 (ADR 0074): 가운데 하얀 칸에 앱 아이콘 모양, 둘레에 옅은 점·네모·마름모·고리·반달이
/// 제각기 깜박이며 바깥으로 갈수록 흐려진다. 시스템에서 '동작 줄이기'를 켰으면 멈춘 그림 한 장.
/// [veil] 을 주면 그 색을 바탕에 깐다 (대화 속 작은 칸: 흐린 내 사진 위).
class AiWorkingVisual extends StatefulWidget {
  const new({super.key, this.veil});

  final Color? veil;

  /// 한 바퀴 시간.
  static const Duration period = BcMotion.workingLoop;

  @override
  State<AiWorkingVisual> createState() => _AiWorkingVisualState();
}

class _AiWorkingVisualState extends State<AiWorkingVisual> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: AiWorkingVisual.period,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = BcTheme.of(context);
    return RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, box) {
          final tile = AiWorkingPainter.tileFor(box.biggest);
          return Stack(
            alignment: Alignment.center,
            // 받은 자리를 다 채운다 (가운데 칸 크기로 줄어들면 그림이 한쪽으로 쏠린다).
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _c,
                  builder: (_, _) => CustomPaint(
                    painter: AiWorkingPainter(t: _c.value, ink: p.textPrimary, veil: widget.veil),
                  ),
                ),
              ),
              // 가운데 칸은 움직이지 않는다 (눈이 쉴 자리).
              Center(
                child: Container(
                  key: const ValueKey('ai.working.tile'),
                  width: tile,
                  height: tile,
                  decoration: ShapeDecoration(
                    color: p.canvas,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tile * 0.28),
                      side: BorderSide(color: p.border),
                    ),
                    shadows: [
                      BoxShadow(
                        color: p.shadow,
                        blurRadius: BcSpace.xl,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  // 앱 아이콘의 손거울 모양 (오너: 장식 별 말고 우리 아이콘).
                  child: Center(
                    child: BcAppMark(size: tile * 0.62, color: p.accent),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 둘레 모양 하나: 자리·크기·모양·깜박임 시작·바깥 흐림 (0~1, 1 = 가장 진함).
typedef AiWorkingShape = ({Offset at, double size, int kind, double phase, double fade});

/// 둘레의 옅은 모양들. [t] 0~1 이 한 바퀴, 모양마다 한 번씩 가장 진해진다.
class AiWorkingPainter extends CustomPainter {
  const new({required this.t, required this.ink, this.veil});

  final double t;
  final Color ink;
  final Color? veil;

  /// 모양 사이 칸 (논리 픽셀). 크기와 상관없이 같은 촘촘함.
  static const double step = 20;

  /// 모양 종류: 동그라미 · 네모 · 마름모 · 고리 · 반달 · 십자 · 세모 · 별 · 짧은 막대.
  static const kinds = 9;

  /// 가운데 칸 한 변.
  static double tileFor(Size size) => (size.shortestSide * 0.2).clamp(44.0, 72.0);

  /// 깜박임 0.25~1. 한 바퀴에 한 번 가장 진해진다.
  static double twinkle(double phase, double t) =>
      0.625 + 0.375 * math.cos((t - phase) * 2 * math.pi);

  static final Map<Size, List<AiWorkingShape>> _cache = {};

  /// [size] 안의 모양들. 늘 같은 씨앗이라 같은 크기면 같은 그림 (찍을 때마다 바뀌지 않게).
  static List<AiWorkingShape> shapes(Size size) {
    if (_cache.length > 8) _cache.clear();
    return _cache.putIfAbsent(size, () {
      final center = size.center(Offset.zero);
      final hole = tileFor(size) * 0.9;
      // 둥글게 퍼진다 (화면 네모를 따라가지 않게): 짧은 변 기준 원.
      final outer = size.shortestSide * 0.5;
      var seed = 11;
      double rnd() => (seed = (seed * 9301 + 49297) % 233280) / 233280;
      final out = <AiWorkingShape>[];
      for (var y = center.dy - outer; y <= center.dy + outer; y += step) {
        for (var x = center.dx - outer; x <= center.dx + outer; x += step) {
          final r = (Offset(x, y) - center).distance;
          if (r > outer) continue;
          // 가운데 칸 자리는 비고(inner 가 0 아래), 곁은 천천히 나타나고, 반 너머는 바깥으로 흐려진다.
          final inner = math.min(1, (r - hole) / (hole * 0.25));
          final edge = r < outer * 0.55 ? 1 : math.max(0, 1 - (r - outer * 0.55) / (outer * 0.45));
          final fade = (inner * edge).toDouble();
          // 사진처럼 촘촘한 판: 가운데 쪽은 거의 다 차고 바깥으로 갈수록 듬성해진다.
          if (fade < 0.06 || rnd() > 0.7 + fade * 0.3) continue;
          out.add((
            at: Offset(x, y),
            size: (5 + rnd() * 9) * (0.55 + fade * 0.45),
            kind: (rnd() * kinds).floor(),
            // 가운데에서 먼 것일수록 늦게 진해진다 = 빛이 바깥으로 퍼져 나간다. 조금씩 흩어 둔다.
            phase: (r - hole) / (outer - hole) * 0.85 + rnd() * 0.15,
            fade: fade,
          ));
        }
      }
      return out;
    });
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (veil case final v?) canvas.drawRect(Offset.zero & size, Paint()..color = v);
    final fill = Paint();
    final ring = Paint()..style = PaintingStyle.stroke;
    for (final s in shapes(size)) {
      // 가장 진할 때도 옅게 (흰 바탕에 #C8C8CA 쯤).
      final k = twinkle(s.phase, t);
      final color = ink.withValues(alpha: 0.22 * s.fade * k);
      // 진해질 때 살짝 커진다 (물결이 지나가는 게 보이게).
      final half = s.size / 2 * (0.75 + 0.25 * (k - 0.25) / 0.75);
      final box = Rect.fromCenter(center: s.at, width: half * 2, height: half * 2);
      switch (s.kind) {
        case 0:
          canvas.drawCircle(s.at, half, fill..color = color);
        case 1:
          canvas.drawRRect(
            RRect.fromRectAndRadius(box, const Radius.circular(3)),
            fill..color = color,
          );
        case 2:
          canvas.drawPath(
            Path()
              ..moveTo(s.at.dx, s.at.dy - half * 0.8)
              ..lineTo(s.at.dx + half * 0.8, s.at.dy)
              ..lineTo(s.at.dx, s.at.dy + half * 0.8)
              ..lineTo(s.at.dx - half * 0.8, s.at.dy)
              ..close(),
            fill..color = color,
          );
        case 3:
          canvas.drawCircle(
            s.at,
            half - 1,
            ring
              ..color = color
              ..strokeWidth = 2,
          );
        case 4:
          canvas.drawArc(box, math.pi, math.pi, true, fill..color = color);
        case 5:
          final w = half * 0.42;
          canvas
            ..drawRect(
              Rect.fromCenter(center: s.at, width: half * 2, height: w),
              fill..color = color,
            )
            ..drawRect(Rect.fromCenter(center: s.at, width: w, height: half * 2), fill);
        case 6:
          canvas.drawPath(
            Path()
              ..moveTo(s.at.dx, s.at.dy - half)
              ..lineTo(s.at.dx + half, s.at.dy + half * 0.8)
              ..lineTo(s.at.dx - half, s.at.dy + half * 0.8)
              ..close(),
            fill..color = color,
          );
        case 7:
          final k = half * 0.38;
          canvas.drawPath(
            Path()
              ..moveTo(s.at.dx, s.at.dy - half)
              ..lineTo(s.at.dx + k, s.at.dy - k)
              ..lineTo(s.at.dx + half, s.at.dy)
              ..lineTo(s.at.dx + k, s.at.dy + k)
              ..lineTo(s.at.dx, s.at.dy + half)
              ..lineTo(s.at.dx - k, s.at.dy + k)
              ..lineTo(s.at.dx - half, s.at.dy)
              ..lineTo(s.at.dx - k, s.at.dy - k)
              ..close(),
            fill..color = color,
          );
        default:
          canvas.drawRRect(
            RRect.fromRectAndRadius(
              Rect.fromCenter(center: s.at, width: half * 2, height: half * 0.6),
              Radius.circular(half),
            ),
            fill..color = color,
          );
      }
    }
  }

  @override
  bool shouldRepaint(AiWorkingPainter old) => old.t != t || old.ink != ink || old.veil != veil;
}
