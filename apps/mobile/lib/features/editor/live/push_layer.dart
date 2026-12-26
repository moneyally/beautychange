import 'dart:async';
import 'dart:math' as math;

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// 손으로 다듬는 붓 하나: 방식·크기·세기와, 한 획이 끝나면 부를 곳.
@immutable
class PushBrush {
  const new({
    required this.mode,
    required this.size,
    required this.strength,
    required this.zoom,
    required this.onStroke,
    this.mosaic,
    this.draw,
  });

  final PushMode mode;

  /// 0~1 (막대 10~100). 보이는 사진 긴 변의 2~14%.
  final double size;

  /// 0~1.
  final double strength;

  /// 지금 확대 배율 — 확대하면 붓도 그만큼 작은 자리를 만진다 (손가락 아래 크기는 늘 같다).
  final ValueListenable<double> zoom;
  final ValueChanged<PushStroke> onStroke;

  /// 모자이크 붓이면 획을 모자이크로 바꾸는 법. 톡 누르기만 해도 한 획이다.
  final MosaicStroke Function(PushStroke stroke)? mosaic;

  /// 그리기 붓이면 획을 그림으로 바꾸는 법. 펜은 훨씬 가늘고, 톡 누르면 점 하나.
  final DrawStroke Function(PushStroke stroke)? draw;

  /// 톡 누르기만 해도 한 획인 붓.
  bool get dots => mosaic != null || draw != null;

  double radiusOn(Size box) =>
      box.longestSide * (draw == null ? 0.02 + 0.12 * size : 0.0015 + 0.0185 * size) / zoom.value;
}

/// 사진 위에서 손가락 하나를 획으로 바꾼다. 두 번째 손가락이 닿으면 긋던 획을 버리고 확대에 양보한다 (zoom_stage.dart).
class PushLayer extends StatefulWidget {
  const new({
    super.key,
    required this.brush,
    required this.recipe,
    required this.baseW,
    required this.baseH,
    required this.onChanged,
    required this.onDone,
  });

  final PushBrush brush;
  final LiveRecipe recipe;
  final int baseW;
  final int baseH;

  /// 긋는 동안의 획 (null = 버렸다).
  final ValueChanged<PushStroke?> onChanged;
  final ValueChanged<PushStroke> onDone;

  @override
  State<PushLayer> createState() => _PushLayerState();
}

class _PushLayerState extends State<PushLayer> {
  /// 키우기·줄이기·되살리기는 누르고 있는 동안 이 간격으로 한 번씩 더.
  static const _hold = Duration(milliseconds: 60);

  /// 붓 크기·방식을 바꾸면 가운데에 붓 크기를 잠깐 보여 준다.
  static const _peek = Duration(milliseconds: 700);

  final _down = <int>{};
  PushStroke? _stroke;
  Offset? _finger;
  Timer? _timer;
  Timer? _peekTimer;
  bool _peeking = false;

  @override
  void didUpdateWidget(PushLayer old) {
    super.didUpdateWidget(old);
    if (old.brush.size != widget.brush.size) {
      _peeking = true;
      _peekTimer?.cancel();
      _peekTimer = Timer(_peek, () {
        if (mounted) setState(() => _peeking = false);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _peekTimer?.cancel();
    super.dispose();
  }

  Offset _base(Offset p, Size box) {
    final b = widget.recipe.outToBase(widget.baseW, widget.baseH, box, p);
    // 밀기는 저장될 값 그대로 긋는다. 그리기·모자이크는 제 자릿수로 저장한다.
    if (!widget.brush.dots) return Offset(PushStroke.cut(b.dx), PushStroke.cut(b.dy));
    return Offset(b.dx.clamp(0.0, 1.0), b.dy.clamp(0.0, 1.0));
  }

  /// 화면 길이 → 사진 긴 변 대비 (자르기·돌리기·확대 뒤에도 손가락 아래 크기 그대로).
  double _radius(Size box) {
    final r = widget.recipe;
    final a = r.outToBase(widget.baseW, widget.baseH, box, Offset.zero);
    final b = r.outToBase(widget.baseW, widget.baseH, box, Offset(widget.brush.radiusOn(box), 0));
    final d = Offset((b.dx - a.dx) * widget.baseW, (b.dy - a.dy) * widget.baseH);
    return d.distance / math.max(widget.baseW, widget.baseH);
  }

  double _far(Offset a, Offset b) =>
      Offset((b.dx - a.dx) * widget.baseW, (b.dy - a.dy) * widget.baseH).distance /
      math.max(widget.baseW, widget.baseH);

  void _put(PushStroke s) {
    _stroke = s;
    widget.onChanged(s);
  }

  void _start(PointerDownEvent e, Size box) {
    _down.add(e.pointer);
    if (_down.length > 1) {
      _drop();
      return;
    }
    final b = widget.brush;
    final r = _radius(box);
    setState(() => _finger = e.localPosition);
    _put(
      PushStroke(
        mode: b.mode,
        r: b.dots ? r : PushStroke.radius(PushStroke.cut(r)),
        k: b.dots ? b.strength : PushStroke.cut(b.strength),
        points: [_base(e.localPosition, box)],
      ),
    );
    if (b.mode != PushMode.push) {
      _timer = Timer.periodic(_hold, (_) {
        final s = _stroke;
        if (s != null && s.points.length < maxPushPoints) _put(s.add(s.points.last));
      });
    }
  }

  void _move(PointerMoveEvent e, Size box) {
    final s = _stroke;
    // 긋는 중에 붓이 화면에서 빠져도 손가락 소식은 뗄 때까지 온다.
    if (s == null || !mounted) return;
    setState(() => _finger = e.localPosition);
    final p = _base(e.localPosition, box);
    // 촘촘히 적을수록 매끈하지만 저장이 커진다 — 붓의 1/10 마다. 가는 펜은 긴 변의 0.4% 마다(곡선으로 이어 그린다).
    final gap = widget.brush.draw == null ? 0.1 * s.r : math.max(0.1 * s.r, 0.004);
    if (s.points.length < maxPushPoints && _far(s.points.last, p) >= gap) _put(s.add(p));
  }

  void _end(PointerEvent e) {
    _down.remove(e.pointer);
    _timer?.cancel();
    var s = _stroke;
    _stroke = null;
    if (!mounted) return;
    setState(() => _finger = null);
    if (s == null) return;
    if (widget.brush.dots && s.points.length == 1) s = s.add(s.points.first);
    if (s.draws) {
      widget.onDone(s);
    } else {
      widget.onChanged(null);
    }
  }

  void _cancel(PointerEvent e) {
    _down.remove(e.pointer);
    _drop();
  }

  void _drop() {
    _timer?.cancel();
    if (!mounted) return;
    if (_finger != null) setState(() => _finger = null);
    if (_stroke == null) return;
    _stroke = null;
    widget.onChanged(null);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final box = constraints.biggest;
      final at = _finger ?? (_peeking ? box.center(Offset.zero) : null);
      return Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) => _start(e, box),
        onPointerMove: (e) => _move(e, box),
        onPointerUp: _end,
        onPointerCancel: _cancel,
        child: AnimatedOpacity(
          opacity: at == null ? 0 : 1,
          duration: BcMotion.fast,
          child: CustomPaint(
            size: box,
            painter: at == null
                ? null
                : _RingPainter(at, widget.brush.radiusOn(box), 1 / widget.brush.zoom.value),
          ),
        ),
      );
    },
  );
}

/// 붓 크기 고리. 밝은 사진·어두운 사진 모두에서 보이게 어두운 선 위에 흰 선 (사진 위라 테마 색을 안 쓴다).
class _RingPainter extends CustomPainter {
  new(this.at, this.r, this.thin);

  final Offset at;
  final double r;

  /// 확대해도 선 굵기는 그대로.
  final double thin;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (w, c) in [(3.5, const Color(0x59000000)), (1.5, const Color(0xFFFFFFFF))]) {
      canvas.drawCircle(
        at,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w * thin
          ..color = c,
      );
    }
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.at != at || old.r != r || old.thin != thin;
}
