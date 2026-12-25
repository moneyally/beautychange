// 화장을 크게 확대해 자연스러운지 눈으로 본다 (전체 시험에 안 들어감).
//   FACES_JSON=… [ONLY=studio] [LOOK=glam] flutter test test_shots/makeup_close_test.dart
//   → test_shots/out/makeup_close.png (원본 | 룩 처음 값 | 기기 시험에서 다 올린 값 — 저장과 같은 길 / 눈 칸, 입 칸)
import 'dart:convert';
import 'dart:io';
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

class _Fixed implements FaceLocator {
  new(this.face);

  final FaceGeometry face;

  @override
  Future<List<FaceGeometry>> locate(ui.Image image) async => [face];
}

RenderPlan _plan(Map<String, Map<String, Object?>> ops) {
  var stack = EditStack.empty;
  for (final MapEntry(:key, :value) in ops.entries) {
    stack = stack.apply(EditOp(id: key, type: key, params: value, createdAt: DateTime(2026)));
  }
  return RenderPlan.build(stack);
}

void main() {
  final env = Platform.environment;
  final path = env['FACES_JSON'];
  final only = (env['ONLY'] ?? 'studio').split(',');
  final look = env['LOOK'] ?? 'glam';
  final plans = [
    _plan({
      'makeup.look': {'look': look, 'amount': 60},
    }),
    _plan({
      'beauty.auto': {'amount': 100},
      'face.shape.slim': {'amount': 60},
      'face.eyes.size': {'amount': 40},
      'face.midface.length': {'amount': -60},
      'face.eyes.aegyo': {'amount': 60},
      'makeup.look': {'look': look, 'amount': 80},
    }),
  ];
  testWidgets('확대', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = [
        for (final s in jsonDecode(File(path!).readAsStringSync()) as List)
          if (only.any(((s as Map)['file'] as String).contains)) s,
      ];
      final dir = Directory.systemTemp.createTempSync('close');
      const w = 640.0;
      const eyeH = 320.0;
      const lipH = 290.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      Future<ui.Image> open(String p) async =>
          (await (await ui.instantiateImageCodec(File(p).readAsBytesSync())).getNextFrame()).image;
      for (final (ri, shot) in shots.indexed) {
        final file = shot['file'] as String;
        final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
        final images = [await open(file)];
        for (final (i, plan) in plans.indexed) {
          final r = await DartExporter(faces: FaceStore(_Fixed(f))).export(
            ExportRequest(
              sourcePath: file,
              plan: plan,
              outPath: '${dir.path}/$ri$i.png',
              format: ImageFormat.png,
            ),
          );
          images.add(await open(r.path));
        }
        final y = ri * (eyeH + lipH);
        for (final (ci, im) in images.indexed) {
          Offset px(Offset p) => Offset(p.dx * im.width, p.dy * im.height);
          final eyes = (px(f.leftEyeCenter) + px(f.rightEyeCenter)) / 2;
          final span = (px(f.rightEyeCenter) - px(f.leftEyeCenter)).distance;
          void cut(Offset at, double wide, double top, double h) => c.drawImageRect(
            im,
            Rect.fromCenter(center: at, width: wide, height: wide * h / w),
            Rect.fromLTWH(ci * (w + 8), top, w, h),
            Paint()..filterQuality = FilterQuality.high,
          );
          cut(eyes - Offset(0, span * 0.08), span * 2.2, y, eyeH);
          cut(
            px(FaceGeometry.meanOf([...f.upperLip, ...f.mouth])) -
                Offset(0, ci == 2 ? span * 0.1 : 0),
            span * 1.5,
            y + eyeH,
            lipH,
          );
        }
      }
      final out = await rec.endRecording().toImage(
        (w * 3 + 16).round(),
        ((eyeH + lipH) * shots.length).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/makeup_close.png').writeAsBytesSync(png!.buffer.asUint8List());
      dir.deleteSync(recursive: true);
    });
  });
}
