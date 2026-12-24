import 'dart:math' as math;

import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';

/// 효과 고르는 판의 칸 그림: 선으로 그린 얼굴 위에 그 효과를 실제로 그린다 (같은 부품·같은 그리기 함수).
/// 아이콘 하나로 36개를 구분할 수 없어서 — 칸마다 결과가 미리 보인다.
class FaceFxThumb extends StatelessWidget {
  const new({required this.effect, required this.line, super.key});

  final FaceEffectDef effect;

  /// 얼굴 선 색 (테마 글자색 쪽).
  final Color line;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: CustomPaint(painter: _ThumbPainter(facePartsOf(effect), line), size: Size.infinite),
  );
}

/// 칸 안에 맞춘 얼굴 (0~1). 귀·왕관·떨어지는 가루가 들어가게 얼굴을 칸 아래쪽에 작게 둔다.
FaceGeometry thumbFace() {
  // 기준 얼굴(눈 사이 0.17)을 칸 가운데 아래쪽으로 [k] 배 키운다.
  const k = 1.3;
  const cx = 0.5;
  const cy = 0.6;
  Offset at(double dx, double dy) => Offset(cx + dx * k, cy + dy * k);
  List<Offset> ell(double x, double y, double rx, double ry, int n) => [
    for (var i = 0; i < n; i++)
      at(x + math.cos(i / n * 2 * math.pi) * rx, y + math.sin(i / n * 2 * math.pi) * ry),
  ];
  return FaceGeometry(
    oval: ell(0, 0.07, 0.2, 0.26, 36),
    leftEye: ell(-0.085, 0, 0.03, 0.011, 16),
    rightEye: ell(0.085, 0, 0.03, 0.011, 16),
    leftBrow: [at(-0.12, -0.055), at(-0.05, -0.062)],
    rightBrow: [at(0.05, -0.062), at(0.12, -0.055)],
    noseBottom: [at(-0.025, 0.1), at(0, 0.105), at(0.025, 0.1)],
    upperLip: [at(-0.045, 0.145), at(0, 0.14), at(0.045, 0.145)],
    mouth: [at(-0.04, 0.175), at(0, 0.182), at(0.04, 0.175)],
    leftCheek: [at(-0.11, 0.085)],
    rightCheek: [at(0.11, 0.085)],
  );
}

class _ThumbPainter extends CustomPainter {
  new(this.parts, this.line);

  final List<FacePart> parts;
  final Color line;

  /// 얼굴 바탕: 차가운 연회색 (곱해 섞는 블러셔·판다 무늬가 다크 모드에서도 보이게 늘 밝게).
  static const skin = Color(0xFFEDEDF1);

  @override
  void paint(Canvas canvas, Size size) {
    final face = thumbFace();
    Offset px(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    final oval = Path()..addPolygon([for (final p in face.oval) px(p)], true);
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.shortestSide * 0.012
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas
      ..drawPath(oval, Paint()..color = skin)
      ..drawPath(oval, stroke);
    for (final eye in [face.leftEye, face.rightEye]) {
      canvas.drawPath(Path()..addPolygon([for (final p in eye) px(p)], true), stroke);
    }
    final m = [for (final p in face.mouth) px(p)];
    canvas.drawLine(m.first, m.last, stroke);
    paintFaceEffect(canvas, size, [face], parts, t: 0.3);
  }

  @override
  bool shouldRepaint(_ThumbPainter old) => old.line != line || !identical(old.parts, parts);
}
