import 'dart:math' as math;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:material_ui/material_ui.dart';

/// 정면 얼굴 하나 (0~1). 눈 가운데 [cx]±0.1, 높이 [cy]. [tilt] 라디안만큼 기울이고 [size] 배로 줄인다(멀리 있는 얼굴).
FaceGeometry testFace({
  double cx = 0.5,
  double cy = 0.45,
  double tilt = 0,
  bool swapEyes = false,
  double size = 1,
}) {
  Offset rot(double x, double y) {
    final dx = (x - cx) * size;
    final dy = (y - cy) * size;
    return Offset(
      cx + dx * math.cos(tilt) - dy * math.sin(tilt),
      cy + dx * math.sin(tilt) + dy * math.cos(tilt),
    );
  }

  List<Offset> ell(double x, double y, double rx, double ry, int n) => [
    for (var i = 0; i < n; i++)
      rot(x + math.cos(i / n * 2 * math.pi) * rx, y + math.sin(i / n * 2 * math.pi) * ry),
  ];
  final a = ell(cx - 0.1, cy, 0.035, 0.012, 16);
  final b = ell(cx + 0.1, cy, 0.035, 0.012, 16);
  return FaceGeometry(
    oval: ell(cx, cy + 0.08, 0.22, 0.3, 36),
    leftEye: swapEyes ? b : a,
    rightEye: swapEyes ? a : b,
    leftBrow: [rot(cx - 0.14, cy - 0.06), rot(cx - 0.06, cy - 0.07)],
    rightBrow: [rot(cx + 0.06, cy - 0.07), rot(cx + 0.14, cy - 0.06)],
    noseBottom: [rot(cx - 0.03, cy + 0.12), rot(cx, cy + 0.125), rot(cx + 0.03, cy + 0.12)],
    upperLip: [rot(cx - 0.05, cy + 0.17), rot(cx + 0.05, cy + 0.17)],
    mouth: [rot(cx - 0.05, cy + 0.21), rot(cx + 0.05, cy + 0.21)],
    leftCheek: [rot(cx - 0.13, cy + 0.1)],
    rightCheek: [rot(cx + 0.13, cy + 0.1)],
    innerUpperLip: [rot(cx - 0.045, cy + 0.19), rot(cx, cy + 0.192), rot(cx + 0.045, cy + 0.19)],
    innerLowerLip: [rot(cx - 0.045, cy + 0.19), rot(cx, cy + 0.192), rot(cx + 0.045, cy + 0.19)],
    leftBrowBottom: [rot(cx - 0.14, cy - 0.045), rot(cx - 0.06, cy - 0.055)],
    rightBrowBottom: [rot(cx + 0.06, cy - 0.055), rot(cx + 0.14, cy - 0.045)],
  );
}
