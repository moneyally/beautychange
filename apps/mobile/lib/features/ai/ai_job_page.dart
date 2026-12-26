import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/analytics/events.g.dart';
import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/core/l10n/ai_labels.g.dart';
import 'package:beautychange/core/state/providers.dart';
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
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: 3 / 4,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(BcRadius.xl),
                        child: failed == null
                            ? const AiWorkingVisual()
                            : ColoredBox(color: p.surface),
                      ),
                    ),
                  ),
                ),
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: box.maxHeight * 0.75),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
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
                          OutlinedButton.icon(
                            key: const ValueKey('ai.job.stop'),
                            onPressed: _stopping ? null : () => unawaited(_stop()),
                            icon: const Icon(Icons.stop_rounded),
                            label: Text(l.aiStopButton),
                          ),
                        ],
                        if (failed != null) ...[
                          const SizedBox(height: BcSpace.lg),
                          FilledButton(
                            key: const ValueKey('ai.job.retry'),
                            onPressed: _retry,
                            child: Text(l.aiRegenerate),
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

/// 격자 + 안개. 시스템에서 '동작 줄이기'를 켰으면 멈춘 그림 한 장.
class AiWorkingVisual extends StatefulWidget {
  const new({super.key});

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
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, _) => CustomPaint(
          painter: AiWorkingPainter(
            t: _c.value,
            base: p.surface,
            tile: p.surfaceRaised,
            glow: p.accentSoft,
            fog: p.canvas,
          ),
        ),
      ),
    );
  }
}

/// 4×5 둥근 칸이 대각선 물결로 밝아지고, 큰 안개 셋이 천천히 떠다닌다. [t] 0~1 이 한 바퀴.
class AiWorkingPainter extends CustomPainter {
  const new({
    required this.t,
    required this.base,
    required this.tile,
    required this.glow,
    required this.fog,
  });

  final double t;
  final Color base;
  final Color tile;
  final Color glow;
  final Color fog;

  static const cols = 4;
  static const rows = 5;

  /// 칸 (c, r) 의 밝기 0~1. 대각선을 따라 한 바퀴에 한 번 지나간다.
  static double wave(int c, int r, double t) {
    final phase = (c + r) / (cols + rows - 2);
    final x = (t - phase) * 2 * math.pi;
    return (math.cos(x) + 1) / 2;
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    const gap = 6.0;
    final w = (size.width - gap * (cols + 1)) / cols;
    final h = (size.height - gap * (rows + 1)) / rows;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        final k = wave(c, r, t);
        final rect = Rect.fromLTWH(gap + c * (w + gap), gap + r * (h + gap), w, h);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect.deflate(k * 2), const Radius.circular(BcRadius.md)),
          Paint()..color = Color.lerp(tile, glow, k * 0.9)!,
        );
      }
    }
    for (var i = 0; i < 3; i++) {
      final a = (t + i / 3) * 2 * math.pi;
      final center = Offset(
        size.width * (0.5 + 0.35 * math.cos(a + i)),
        size.height * (0.5 + 0.3 * math.sin(a * 0.7 + i * 2)),
      );
      final radius = size.shortestSide * (0.45 + 0.1 * math.sin(a));
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(colors: [fog.withValues(alpha: 0.55), fog.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(AiWorkingPainter old) =>
      old.t != t || old.base != base || old.tile != tile || old.glow != glow || old.fog != fog;
}
