// 메이크업 룩 5개 눈 확인 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces3.json flutter test test_shots/makeup_looks_test.dart → test_shots/out/makeup_looks.png
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:edit_core/edit_core.dart';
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
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

RenderPlan _look(String id) => RenderPlan.build(
  EditStack.empty.apply(
    EditOp(
      id: 'o',
      type: 'makeup.look',
      params: {'look': id, 'amount': 100},
      createdAt: DateTime(2026, 12, 24),
    ),
  ),
);

void main() {
  final path = Platform.environment['FACES_JSON'];
  testWidgets('룩 5개', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final want = ['studio_profile', 'yearbook_y2k', 'cafe_snap'];
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .where((s) => want.any((w) => (s['file'] as String).contains(w)))
          .toList();
      final looks = ['none', ...makeupLooks.keys];
      const cell = 300.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (ri, shot) in shots.indexed) {
        final src = (await (await ui.instantiateImageCodec(
          File(shot['file'] as String).readAsBytesSync(),
        )).getNextFrame()).image;
        final size = Size(src.width.toDouble(), src.height.toDouble());
        final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
        final xs = f.oval.map((p) => p.dx * size.width);
        final ys = f.oval.map((p) => p.dy * size.height);
        final box = Rect.fromLTRB(
          xs.reduce((a, b) => a < b ? a : b),
          ys.reduce((a, b) => a < b ? a : b),
          xs.reduce((a, b) => a > b ? a : b),
          ys.reduce((a, b) => a > b ? a : b),
        );
        final crop = Rect.fromCenter(
          center: box.center,
          width: box.longestSide * 1.1,
          height: box.longestSide * 1.1,
        );
        for (final (ci, id) in looks.indexed) {
          final r2 = ui.PictureRecorder();
          final c2 = ui.Canvas(r2)..drawImage(src, Offset.zero, Paint());
          if (id != 'none') {
            paintMakeup(
              c2,
              size,
              makeupOf(_look(id)),
              [f],
              baseW: src.width,
              baseH: src.height,
              toOut: (x, y) => Offset(x * size.width, y * size.height),
            );
          }
          final im = await r2.endRecording().toImage(src.width, src.height);
          c.drawImageRect(
            im,
            crop,
            Rect.fromLTWH(ci * cell, ri * cell, cell, cell),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
      }
      final out = await rec.endRecording().toImage(
        (cell * looks.length).round(),
        (cell * shots.length).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/makeup_looks.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
