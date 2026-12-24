// 원탭 보정 눈 확인 (전체 시험에 안 들어감) — 저장기 그대로 (원본 → 잡티·주름 → 필터 → 피부 셰이더 → 화장).
//   FACES_JSON=/path/faces3.json flutter test test_shots/beauty_auto_test.dart → test_shots/out/beauty_auto.png
// 칸: 원본 | 원탭 30(기본) | 원탭 70
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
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

class _Faces implements FaceLocator {
  new(this.faces);
  final List<FaceGeometry> faces;
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

void main() {
  final path = Platform.environment['FACES_JSON'];
  testWidgets('원탭', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .where((s) => (s['faces'] as List).isNotEmpty)
          .take(4)
          .toList();
      const cell = 360.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      final dir = Directory.systemTemp.createTempSync('ba');
      for (final (ri, shot) in shots.indexed) {
        final file = shot['file'] as String;
        final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
        final ex = DartExporter(faces: FaceStore(_Faces([f])));
        Future<ui.Image> run(int amount) async {
          final out = '${dir.path}/o$ri$amount.png';
          await ex.export(
            ExportRequest(
              sourcePath: file,
              plan: RenderPlan.build(
                EditStack.empty.apply(
                  EditOp(
                    id: 'a',
                    type: 'beauty.auto',
                    params: {'amount': amount},
                    createdAt: DateTime(2026, 12, 24),
                  ),
                ),
              ),
              outPath: out,
              format: ImageFormat.png,
              maxLongEdge: 1280,
            ),
          );
          return (await (await ui.instantiateImageCodec(
            File(out).readAsBytesSync(),
          )).getNextFrame()).image;
        }

        final row = [await run(0), await run(30), await run(70)];
        final w = row.first.width;
        final h = row.first.height;
        final xs = f.oval.map((p) => p.dx * w);
        final ys = f.oval.map((p) => p.dy * h);
        final box = Rect.fromLTRB(
          xs.reduce(math.min),
          ys.reduce(math.min),
          xs.reduce(math.max),
          ys.reduce(math.max),
        );
        final crop = Rect.fromCenter(
          center: box.center,
          width: box.longestSide * 0.9,
          height: box.longestSide * 0.9,
        );
        for (final (ci, im) in row.indexed) {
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
      File('test_shots/out/beauty_auto.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
