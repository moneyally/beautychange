// 얼굴 부위 도구 눈 확인 (전체 시험에 안 들어감, ADR 0039).
//   FACES_JSON=/path/faces_all.json PHOTO=studio_profile flutter test test_shots/face_parts_test.dart
// 결과: test_shots/out/parts_<사진>.png — 도구마다 [끝까지 −] [원본] [끝까지 +]. 얼굴 점은 MediaPipe 로 미리 잰 것.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/warp_render.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

void main() {
  final path = Platform.environment['FACES_JSON'];
  final photo = Platform.environment['PHOTO'] ?? 'studio_profile';
  testWidgets('부위 도구', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final program = (await liveWarpProgram())!;
      final shot = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .firstWhere((s) => (s['file'] as String).contains(photo));
      final src = (await (await ui.instantiateImageCodec(
        File(shot['file'] as String).readAsBytesSync(),
      )).getNextFrame()).image;
      final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
      final b = faceBox(f);
      final side = b.height * src.height * 1.5;
      final crop = Rect.fromCenter(
        center: Offset(b.center.dx * src.width, (b.center.dy - b.height * 0.02) * src.height),
        width: side,
        height: side,
      );
      const cell = 300.0;
      const groups = 3;
      final ids = [...reshapeTools]..remove('face.shape.slim');
      final rows = (ids.length / groups).ceil();
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (i, id) in ids.indexed) {
        final both = ToolRegistry.builtIn[id]!.params.first.min! < 0;
        for (final (k, v) in [if (both) -1.0 else 0.5, 0.0, 1.0].indexed) {
          final out = await warpImage(program, src, [f], v == 0 ? noReshape : Reshape({id: v}));
          final at = Offset((i % groups) * cell * 3 + k * cell, (i ~/ groups) * (cell + 24));
          c.drawImageRect(
            out,
            crop,
            at & const Size(cell, cell),
            Paint()..filterQuality = FilterQuality.high,
          );
          if (k == 0) {
            (TextPainter(
              text: TextSpan(
                text: id,
                style: const TextStyle(color: Color(0xFFFFFF00), fontSize: 14),
              ),
              textDirection: TextDirection.ltr,
            )..layout()).paint(c, at + const Offset(4, cell + 2));
          }
        }
      }
      final out = await rec.endRecording().toImage(
        (cell * 3 * groups).round(),
        ((cell + 24) * rows).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/parts_$photo.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
