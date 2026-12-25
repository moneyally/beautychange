import 'dart:async';

import 'package:beautychange/core/design/tokens.g.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 다리 길이: 늘릴 띠를 정하는 두 줄. 줄이나 손잡이를 끌면 옮겨진다. 자리는 원본 0~1 이라 이미 늘린 사진 위에서도 맞다.
class LegsFrame extends StatefulWidget {
  const new({super.key, required this.band, required this.space, required this.onChanged});

  /// 저장 값 그대로 (없으면 처음 자리).
  final Object? band;
  final DecorSpace space;
  final ValueChanged<Map<String, Object?>> onChanged;

  @override
  State<LegsFrame> createState() => _LegsFrameState();
}

class _LegsFrameState extends State<LegsFrame> {
  /// 잡은 줄 (true = 위).
  bool? _held;

  void _down(Offset p) {
    final (top, bottom) = legsBand(widget.band);
    final (a, b) = (_far(p, top), _far(p, bottom));
    // 줄 근처(48dp 안)를 잡아야 끌린다. 두 줄이 가까우면 더 가까운 쪽.
    if (a > BcSize.touchTarget / 2 && b > BcSize.touchTarget / 2) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _held = a <= b);
  }

  /// 손가락에서 줄까지.
  double _far(Offset p, double y) {
    final along = widget.space.toOut(1, y) - widget.space.toOut(0, y);
    final d = p - widget.space.toOut(0.5, y);
    return along.distance == 0
        ? d.distance
        : (d.dx * along.dy - d.dy * along.dx).abs() / along.distance;
  }

  void _move(Offset p) {
    final held = _held;
    if (held == null) return;
    final (top, bottom) = legsBand(widget.band);
    final y = widget.space.toBase(p).dy.clamp(0.0, 1.0);
    widget.onChanged(
      held
          ? legsBandValue(y.clamp(0.0, bottom - Bend.minBand), bottom)
          : legsBandValue(top, y.clamp(top + Bend.minBand, 1.0)),
    );
  }

  void _up() {
    if (_held != null) setState(() => _held = null);
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: AppLocalizations.of(context).legsHint,
    child: GestureDetector(
      key: const ValueKey('editor.legs'),
      behavior: HitTestBehavior.opaque,
      onPanDown: (d) => _down(d.localPosition),
      onPanUpdate: (d) => _move(d.localPosition),
      onPanEnd: (_) => _up(),
      onPanCancel: _up,
      child: CustomPaint(
        size: Size.infinite,
        painter: _LegsPainter(widget.space, legsBand(widget.band), _held),
      ),
    ),
  );
}

class _LegsPainter extends CustomPainter {
  const new(this.space, this.band, this.held);

  final DecorSpace space;
  final (double, double) band;
  final bool? held;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    // 늘릴 띠는 그대로, 나머지는 살짝 어둡게.
    final area = Path()
      ..addPolygon([
        space.toOut(-0.5, band.$1),
        space.toOut(1.5, band.$1),
        space.toOut(1.5, band.$2),
        space.toOut(-0.5, band.$2),
      ], true);
    canvas.drawPath(
      Path.combine(PathOperation.difference, Path()..addRect(Offset.zero & size), area),
      Paint()..color = const Color(0x40000000),
    );
    for (final (y, on) in [(band.$1, held ?? false), (band.$2, held == false)]) {
      final a = space.toOut(-0.5, y);
      final b = space.toOut(1.5, y);
      final m = space.toOut(0.5, y);
      canvas
        ..drawLine(
          a,
          b,
          Paint()
            ..color = const Color(0x66000000)
            ..strokeWidth = 3.5,
        )
        ..drawLine(
          a,
          b,
          Paint()
            ..color = const Color(0xFFFFFFFF)
            ..strokeWidth = 1.5,
        )
        ..drawCircle(m, on ? 13 : 11, Paint()..color = const Color(0x66000000))
        ..drawCircle(m, on ? 12 : 10, Paint()..color = const Color(0xFFFFFFFF));
    }
  }

  @override
  bool shouldRepaint(_LegsPainter old) =>
      old.space != space || old.band != band || old.held != held;
}

/// 원근: 똑바른지 견줄 격자 (손짓은 안 받는다).
class TiltGrid extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) => const IgnorePointer(
    child: CustomPaint(
      key: ValueKey('editor.tilt.grid'),
      size: Size.infinite,
      painter: _GridPainter(),
    ),
  );
}

class _GridPainter extends CustomPainter {
  const new();

  static const _cells = 6;

  @override
  void paint(Canvas canvas, Size size) {
    for (final (color, width) in [(const Color(0x40000000), 2.0), (const Color(0x99FFFFFF), 0.8)]) {
      final line = Paint()
        ..color = color
        ..strokeWidth = width;
      for (var i = 1; i < _cells; i++) {
        final x = size.width * i / _cells;
        final y = size.height * i / _cells;
        canvas
          ..drawLine(Offset(x, 0), Offset(x, size.height), line)
          ..drawLine(Offset(0, y), Offset(size.width, y), line);
      }
    }
  }

  @override
  bool shouldRepaint(_GridPainter old) => false;
}
