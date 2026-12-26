import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/painting.dart';

/// 카메라 프레임에서 얼굴 윤곽 찾기 (반짝이 '얼굴 둘레'·'눈가'와 얼굴 효과 안내용). 시험은 가짜.
abstract interface class FrameFaceFinder {
  /// 바로 세운 프레임 0~1 좌표의 얼굴들 (화면에 보이는 거울과 같게).
  Future<List<FaceGeometry>> find(CameraFrame frame);

  /// 찍은 사진(바로 세운 것)에서. 못 하는 찾기면 빈 목록.
  Future<List<FaceGeometry>> still(ui.Image upright);

  Future<void> close();
}

/// 가장 큰 얼굴을 [f] 의 가운데 정사각형 그림([uprightSquareRgba]) 자리로. 없으면 null.
FaceGeometry? squareFaceOf(List<FaceGeometry> faces, CameraFrame f) {
  double tall(FaceGeometry g) {
    final ys = [for (final p in g.oval) p.dy];
    return ys.isEmpty ? 0 : ys.reduce(math.max) - ys.reduce(math.min);
  }

  if (faces.isEmpty) return null;
  final w = f.uprightWidth;
  final h = f.uprightHeight;
  final s = math.min(w, h);
  final big = faces.reduce((a, b) => tall(a) >= tall(b) ? a : b);
  return mapFace(big, (p) => Offset((p.dx * w - (w - s) / 2) / s, (p.dy * h - (h - s) / 2) / s));
}
