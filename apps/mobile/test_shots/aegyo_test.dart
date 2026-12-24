// 애교살 눈 확인 (전체 시험에 안 들어감): FACES_JSON=/path/faces_all.json flutter test test_shots/aegyo_test.dart
// 결과: test_shots/out/aegyo.png — 줄마다 얼굴 하나, [원본][50][100]. 얼굴 점은 MediaPipe 로 미리 잰 것.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final path = Platform.environment['FACES_JSON'];
  testWidgets('애교살', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      const want = ['studio_profile', 'glow_closeup', 'cinematic_night', 'yearbook_y2k'];
      final shots = [
        for (final s
            in (jsonDecode(File(path!).readAsStringSync()) as List).cast<Map<String, dynamic>>())
          if (want.any((s['file'] as String).contains)) s,
      ];
      const cw = 600.0;
      const ch = 260.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (row, shot) in shots.indexed) {
        final src = (await (await ui.instantiateImageCodec(
          File(shot['file'] as String).readAsBytesSync(),
        )).getNextFrame()).image;
        final g = ((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>;
        List<Offset> p(String k) => [
          for (final v in g[k] as List) Offset((v as List)[0] as double, v[1] as double),
        ];
        final f = FaceGeometry(oval: p('oval'), leftEye: p('leftEye'), rightEye: p('rightEye'));
        final size = Size(src.width.toDouble(), src.height.toDouble());
        final mid = (f.leftEyeCenter + f.rightEyeCenter) / 2;
        final span = (f.rightEyeCenter - f.leftEyeCenter).dx.abs() * size.width * 2.1;
        final crop = Rect.fromCenter(
          center: Offset(mid.dx * size.width, mid.dy * size.height + span * 0.06),
          width: span,
          height: span * ch / cw,
        );
        for (final (i, a) in [0.0, 0.5, 1.0].indexed) {
          final r2 = ui.PictureRecorder();
          final c2 = ui.Canvas(r2)..drawImage(src, Offset.zero, Paint());
          paintMakeup(
            c2,
            size,
            MakeupRecipe(aegyo: a),
            [f],
            baseW: src.width,
            baseH: src.height,
            toOut: (x, y) => Offset(x * size.width, y * size.height),
          );
          c.drawImageRect(
            await r2.endRecording().toImage(src.width, src.height),
            crop,
            Rect.fromLTWH(i * cw, row * ch, cw, ch),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
      }
      final out = await rec.endRecording().toImage((cw * 3).round(), (ch * shots.length).round());
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      File('test_shots/out/aegyo.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
