// 주름 완화 눈 확인 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces3.json flutter test test_shots/wrinkle_test.dart → test_shots/out/wrinkle.png
// 칸: 가짜 주름 얹음 | 주름 완화 100 | 자리 표시
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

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

Future<ui.Image> _draw(int w, int h, void Function(ui.Canvas c) f) {
  final rec = ui.PictureRecorder();
  f(ui.Canvas(rec));
  return rec.endRecording().toImage(w, h);
}

void main() {
  final path = Platform.environment['FACES_JSON'];
  testWidgets('주름', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .where((s) => (s['faces'] as List).isNotEmpty)
          .take(4)
          .toList();
      const cell = 360.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (ri, shot) in shots.indexed) {
        final src = (await (await ui.instantiateImageCodec(
          File(shot['file'] as String).readAsBytesSync(),
        )).getNextFrame()).image;
        final w = src.width;
        final h = src.height;
        final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
        Rect box(List<Offset> ps) => Rect.fromLTRB(
          ps.map((p) => p.dx * w).reduce(math.min),
          ps.map((p) => p.dy * h).reduce(math.min),
          ps.map((p) => p.dx * w).reduce(math.max),
          ps.map((p) => p.dy * h).reduce(math.max),
        );
        final face = box(f.oval);
        final fw = face.width;
        // 가짜 주름: 눈 밑 곡선 두 줄, 눈꼬리 세 줄, 팔자 한 줄씩.
        final lined = await _draw(w, h, (cc) {
          cc.drawImage(src, Offset.zero, Paint());
          final pen = Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = fw * 0.004
            ..color = const Color(0x66603C30);
          for (final eye in [f.leftEye, f.rightEye]) {
            final e = box(eye);
            for (var k = 0; k < 2; k++) {
              final y = e.bottom + e.height * (0.6 + k * 0.5);
              cc.drawPath(
                Path()
                  ..moveTo(e.left, y - e.height * 0.2)
                  ..quadraticBezierTo(e.center.dx, y + e.height * 0.4, e.right, y - e.height * 0.2),
                pen,
              );
            }
            final side = e.center.dx < face.center.dx ? -1.0 : 1.0;
            final corner = Offset(side < 0 ? e.left : e.right, e.center.dy);
            for (var k = -1; k <= 1; k++) {
              cc.drawLine(
                corner + Offset(side * e.width * 0.1, k * e.height * 0.4),
                corner + Offset(side * e.width * 0.45, k * e.height * 0.9),
                pen,
              );
            }
          }
          final nb = box(f.noseBottom);
          final lb = box([...f.upperLip, ...f.mouth]);
          for (final side in const [-1.0, 1.0]) {
            cc.drawLine(
              Offset(side < 0 ? nb.left : nb.right, nb.center.dy) + Offset(side * fw * 0.025, 0),
              Offset(side < 0 ? lb.left : lb.right, lb.center.dy) + Offset(side * fw * 0.04, 0),
              pen..strokeWidth = fw * 0.006,
            );
          }
        });
        final soft = await healImage(lined, RestoreJob(wrinkles: [(face: f, amount: 1)]));
        final crop = Rect.fromCenter(
          center: face.center,
          width: face.longestSide * 0.9,
          height: face.longestSide * 0.9,
        );
        final z = wrinkleZones(f, w.toDouble(), h.toDouble());
        final marked = await _draw(w, h, (cc) {
          cc
            ..drawImage(soft, Offset.zero, Paint())
            ..drawPath(z.zones, Paint()..color = const Color(0x5500FF66))
            ..drawPath(z.eyes, Paint()..color = const Color(0x55FF0066));
        });
        for (final (ci, im) in [lined, soft, marked].indexed) {
          c.drawImageRect(
            im,
            crop,
            Rect.fromLTWH(ci * cell, ri * cell, cell, cell),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
      }
      final out = await rec.endRecording().toImage(
        (cell * 3).round(),
        (cell * shots.length).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/wrinkle.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
