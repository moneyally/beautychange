import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';

/// 카메라에서 눈 크기 (ADR 0064): 편집기 얼굴형(`face_warp.dart`)과 같은 식을 미리보기·동영상 셰이더가 눈마다 한 번씩 푼다.
/// 다른 얼굴형은 카메라에서 안 그린다 — 움직이는 얼굴에서 배경이 같이 휘어 보인다. 눈은 눈 둘레만 바뀐다.
const eyeTool = 'face.eyes.size';

/// 셰이더가 받는 눈 수 (얼굴 셋).
const maxEyes = 6;

/// 눈 하나 = 가운데 x·y (그리는 칸 0~1), 반지름 (칸 너비 비율), 세기. 남는 칸은 0.
Float64List eyeUniforms(
  List<FaceGeometry> faces,
  double amount, {

  /// 얼굴 자리 0~1 이 가리키는 화면 전체와, 그 가운데에서 실제로 그리는 칸.
  required Size whole,
  required Size box,
}) {
  final out = Float64List(maxEyes * 4);
  if (amount <= 0) return out;
  final v = Reshape({eyeTool: amount});
  final shift = Offset((box.width - whole.width) / 2, (box.height - whole.height) / 2);
  var i = 0;
  for (final face in faces) {
    for (final s in faceWarps(face, v, whole).scales) {
      if (i == out.length) return out;
      final c = s.c + shift;
      out[i++] = c.dx / box.width;
      out[i++] = c.dy / box.height;
      out[i++] = s.r / box.width;
      out[i++] = s.a;
    }
  }
  return out;
}
