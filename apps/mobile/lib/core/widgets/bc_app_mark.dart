import 'package:material_ui/material_ui.dart';

/// 앱 아이콘의 손거울 + 렌즈 모양 (ADR 0074). 앱 안에서 '이 앱이 하는 중' 표시로 쓴다.
/// 값은 앱 아이콘을 그리는 design/brand/make_icons.py 와 같다 (한 변 1024 기준) —
/// 시험(bc_app_mark_test)이 그 파일과 맞춰 본다.
abstract final class AppMarkShape {
  static const ringC = Offset(512, 462);
  static const ringOut = 236.0;
  static const ringIn = 177.0;
  static const shineC = Offset(446, 405);
  static const shineR = 56.0;
  static const dotC = Offset(514, 482);
  static const dotR = 19.0;
  static const neck = Rect.fromLTRB(444, 676, 580, 716);
  static const base = Rect.fromLTRB(303, 709, 721, 805);
}

/// 앱 아이콘 모양을 [color] 한 가지로 그린다. 고리 안은 비어 있어 바탕이 비친다.
class BcAppMark extends StatelessWidget {
  const new({super.key, required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _MarkPainter(color)),
  );
}

class _MarkPainter extends CustomPainter {
  const new(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.shortestSide / 1024);
    const m = AppMarkShape.ringC;
    final ring = Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: m, radius: AppMarkShape.ringOut))
      ..addOval(Rect.fromCircle(center: m, radius: AppMarkShape.ringIn));
    final stand = Path()
      ..addRect(AppMarkShape.neck)
      ..addRRect(
        RRect.fromRectAndRadius(AppMarkShape.base, Radius.circular(AppMarkShape.base.height / 2)),
      );
    // 목은 고리 안쪽까지 들어가지 않게 고리 바깥만 남긴다.
    final outside = Path.combine(
      PathOperation.difference,
      stand,
      Path()..addOval(Rect.fromCircle(center: m, radius: AppMarkShape.ringIn)),
    );
    final paint = Paint()..color = color;
    canvas
      ..drawPath(ring, paint)
      ..drawPath(outside, paint)
      ..drawCircle(AppMarkShape.shineC, AppMarkShape.shineR, paint)
      ..drawCircle(AppMarkShape.dotC, AppMarkShape.dotR, paint);
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color;
}
