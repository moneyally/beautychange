import 'package:beautychange/core/design/tokens.g.dart';
import 'package:material_ui/material_ui.dart';

/// 칸을 나누는 선 대신, 옆으로 지나가는 내용이 바탕색으로 부드럽게 사라지게 (ADR 0060).
/// 그리는 곳은 이 위젯의 바깥쪽 — 위([below] = false) 또는 아래.
class BcFadePainter extends CustomPainter {
  const new(this.color, {this.below = false, this.height = BcSpace.lg});

  final Color color;
  final bool below;
  final double height;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(0, below ? size.height : -height, size.width, height);
    final clear = color.withValues(alpha: 0);
    canvas.drawRect(
      r,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: below ? [color, clear] : [clear, color],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(BcFadePainter old) =>
      old.color != color || old.below != below || old.height != height;
}
