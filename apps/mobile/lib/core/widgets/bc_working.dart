import 'dart:math' as math;

import 'package:beautychange/core/design/theme.dart';
import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// '하는 중' 표시 두 가지 (ADR 0075 진행 줄). 시스템 '동작 줄이기'면 둘 다 멈춘 모습.
///
/// [BcShimmer]: 글자 위로 빛 한 줄기가 왼쪽에서 오른쪽으로 훑고 지나간다.
/// [BcWorkingDots]: 네 점이 돌아가며 진해진다 (로즈 — 로즈는 진행·녹화에만 쓴다, ADR 0074).
class BcShimmer extends StatefulWidget {
  const new({super.key, required this.child, this.enabled = true});

  final Widget child;

  /// 끝난 줄은 빛을 끈다.
  final bool enabled;

  /// 한 번 훑는 시간.
  static const Duration period = BcMotion.twinkle;

  @override
  State<BcShimmer> createState() => _BcShimmerState();
}

class _BcShimmerState extends State<BcShimmer> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: BcShimmer.period);

  bool get _moving => widget.enabled && !MediaQuery.disableAnimationsOf(context);

  void _sync() {
    if (_moving) {
      if (!_c.isAnimating) _c.repeat();
    } else {
      _c.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(BcShimmer old) {
    super.didUpdateWidget(old);
    _sync();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// 빛 줄기의 가운데 (-0.5 ~ 1.5, 글자 바깥에서 들어와 바깥으로 나간다).
  static double sweepAt(double t) => -0.5 + 2 * t;

  @override
  Widget build(BuildContext context) {
    if (!_moving) return widget.child;
    final p = BcTheme.of(context);
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final x = sweepAt(_c.value);
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            colors: [p.textTertiary, p.textPrimary, p.textTertiary],
            stops: [
              (x - 0.25).clamp(0, 1),
              x.clamp(0, 1),
              (x + 0.25).clamp(0, 1),
            ],
          ).createShader(rect),
          child: child,
        );
      },
    );
  }
}

/// 네 점이 돌아가며 진해지는 작은 표시 (한 변 [size]).
class BcWorkingDots extends StatefulWidget {
  const new({super.key, this.size = BcSize.backIcon});

  final double size;

  @override
  State<BcWorkingDots> createState() => _BcWorkingDotsState();
}

class _BcWorkingDotsState extends State<BcWorkingDots> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: BcMotion.twinkle);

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
    final color = BcTheme.of(context).accent;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _c,
          builder: (_, _) => CustomPaint(painter: WorkingDotsPainter(t: _c.value, color: color)),
        ),
      ),
    );
  }
}

/// 2×2 점. 시계 방향으로 한 점씩 가장 진해진다. [t] 0~1 이 한 바퀴.
class WorkingDotsPainter extends CustomPainter {
  const new({required this.t, required this.color});

  final double t;
  final Color color;

  /// 점 [i](0 왼쪽 위부터 시계 방향)의 진하기 0.3~1.
  static double level(int i, double t) =>
      0.65 + 0.35 * math.cos((t - i / 4) * 2 * math.pi);

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide * 0.13;
    final a = size.shortestSide * 0.3;
    final c = size.center(Offset.zero);
    final spots = [Offset(-a, -a), Offset(a, -a), Offset(a, a), Offset(-a, a)];
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(c + spots[i], r, Paint()..color = color.withValues(alpha: level(i, t)));
    }
  }

  @override
  bool shouldRepaint(WorkingDotsPainter old) => old.t != t || old.color != color;
}
