// 얼굴 효과 눈 확인용 (전체 시험에 안 들어감): flutter test test_shots/face_fx_preview_test.dart
// 결과: test_shots/out/face_fx.png (저장소에 안 넣음). 가상 인물(ai_covers/studio_profile.webp) 얼굴 윤곽은 손으로 찍은 값.
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 720×1080 로 줄인 그림 좌표 → 0~1.
List<Offset> _ell(double cx, double cy, double rx, double ry, int n, {double rot = 0}) => [
  for (var i = 0; i < n; i++)
    () {
      final a = i / n * 2 * math.pi;
      final x = math.cos(a) * rx;
      final y = math.sin(a) * ry;
      return Offset(
        (cx + x * math.cos(rot) - y * math.sin(rot)) / 720,
        (cy + x * math.sin(rot) + y * math.cos(rot)) / 1080,
      );
    }(),
];
List<Offset> _line(List<(double, double)> ps) => [
  for (final (x, y) in ps) Offset(x / 720, y / 1080),
];

final _face = FaceGeometry(
  oval: _ell(390, 495, 158, 215, 36, rot: -0.17),
  leftEye: _ell(285, 435, 34, 11, 16, rot: -0.2),
  rightEye: _ell(415, 405, 34, 11, 16, rot: -0.2),
  leftBrow: _line([(245, 400), (285, 388), (330, 385)]),
  rightBrow: _line([(380, 368), (420, 356), (462, 360)]),
  noseBottom: _line([(330, 530), (355, 528), (380, 522)]),
  upperLip: _line([(340, 565), (380, 558), (420, 552)]),
  mouth: _line([(345, 600), (385, 598), (420, 590)]),
  leftCheek: _line([(268, 505)]),
  rightCheek: _line([(472, 470)]),
);

void main() {
  testWidgets('얼굴 효과 22개를 가상 인물 사진에 그려 한 장으로', (tester) async {
    await tester.runAsync(() async {
      final data = await rootBundle.load('assets/ai_covers/studio_profile.webp');
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(), targetWidth: 720);
      final src = (await codec.getNextFrame()).image;
      const cell = 300.0;
      const cols = 6;
      const effects = builtInFaceEffects;
      final rows = (effects.length + cols - 1) ~/ cols;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (var i = 0; i < effects.length; i++) {
        final r = ui.PictureRecorder();
        final cc = ui.Canvas(r)..drawImage(src, Offset.zero, ui.Paint());
        paintFaceEffect(cc, const Size(720, 1080), [_face], facePartsOf(effects[i]), t: 0.3);
        final img = await r.endRecording().toImage(720, 1080);
        c.drawImageRect(
          img,
          const Rect.fromLTWH(140, 120, 500, 500),
          Rect.fromLTWH((i % cols) * cell, (i ~/ cols) * cell, cell, cell),
          ui.Paint(),
        );
      }
      final out = await rec.endRecording().toImage((cols * cell).toInt(), (rows * cell).toInt());
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/face_fx.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
