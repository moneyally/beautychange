// 얼굴 효과 옆얼굴·기울인 얼굴 눈 확인 (전체 시험에 안 들어감).
// 얼굴 점: 이 작업 환경에서 MediaPipe 얼굴 점(478, Apache-2.0)을 ML Kit 윤곽 모양으로 옮긴 JSON (FACES_JSON).
//   FACES_JSON=/path/faces.json flutter test test_shots/face_fx_side_test.dart → test_shots/out/face_fx_side.png
// JSON: [{file, w, h, faces: [{yaw, roll, geom: {oval, leftEye, … : [[x,y]…]}}]}] (0~1).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

const _effects = [
  'panda',
  'glasses_cat_eye',
  'glasses_pearl_chain',
  'glasses_shield',
  'glitter_lips',
  'glitter_eyelids',
  'glitter_gold_dust',
  'heart_rain',
];

FaceGeometry _geom(Map<String, dynamic> g) {
  List<Offset> p(String k) => [
    for (final v in (g[k] as List? ?? const [])) Offset((v as List)[0] as double, v[1] as double),
  ];
  return FaceGeometry(
    oval: p('oval'),
    leftEye: p('leftEye'),
    rightEye: p('rightEye'),
    mouth: p('mouth'),
    upperLip: p('upperLip'),
    leftBrow: p('leftBrow'),
    rightBrow: p('rightBrow'),
    noseBottom: p('noseBottom'),
    leftCheek: p('leftCheek'),
    rightCheek: p('rightCheek'),
  );
}

void main() {
  final path = Platform.environment['FACES_JSON'];
  testWidgets('옆얼굴·기울인 얼굴에 효과', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>();
      const cell = 260.0;
      final rows = shots.where((s) => (s['faces'] as List).isNotEmpty).toList();
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (ri, shot) in rows.indexed) {
        final bytes = File(shot['file'] as String).readAsBytesSync();
        final src = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
        final size = Size(src.width.toDouble(), src.height.toDouble());
        final faces = [
          for (final f in shot['faces'] as List) _geom((f as Map)['geom'] as Map<String, dynamic>),
        ];
        // 얼굴들을 감싸는 정사각 칸으로 자른다.
        var box = Rect.zero;
        for (final f in faces) {
          final r = Rect.fromPoints(
            Offset(
              f.oval.map((p) => p.dx).reduce((a, b) => a < b ? a : b) * size.width,
              f.oval.map((p) => p.dy).reduce((a, b) => a < b ? a : b) * size.height,
            ),
            Offset(
              f.oval.map((p) => p.dx).reduce((a, b) => a > b ? a : b) * size.width,
              f.oval.map((p) => p.dy).reduce((a, b) => a > b ? a : b) * size.height,
            ),
          );
          box = box == Rect.zero ? r : box.expandToInclude(r);
        }
        final side = box.longestSide * 1.9;
        final crop = Rect.fromCenter(
          center: box.center - Offset(0, box.height * 0.2),
          width: side,
          height: side,
        );
        for (final (ci, id) in _effects.indexed) {
          final fx = builtInFaceEffects.firstWhere((e) => e.id == id);
          final r = ui.PictureRecorder();
          final cc = ui.Canvas(r)..drawImage(src, Offset.zero, Paint());
          paintFaceEffect(cc, size, faces, facePartsOf(fx), t: 0.3);
          final img = await r.endRecording().toImage(src.width, src.height);
          c.drawImageRect(img, crop, Rect.fromLTWH(ci * cell, ri * cell, cell, cell), Paint());
        }
      }
      final out = await rec.endRecording().toImage(
        (_effects.length * cell).toInt(),
        (rows.length * cell).toInt(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/face_fx_side.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
