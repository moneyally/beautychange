import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/camera/face_fx/face_pose.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';

/// [parts] 를 [w]×[h] 투명 그림에 그린 RGBA.
Future<(Uint8List, int, int)> render(
  List<FacePart> parts,
  List<FaceGeometry> faces, {
  int w = 400,
  int h = 400,
  double t = 0,
}) async {
  final rec = ui.PictureRecorder();
  paintFaceEffect(ui.Canvas(rec), Size(w.toDouble(), h.toDouble()), faces, parts, t: t);
  final im = await rec.endRecording().toImage(w, h);
  final data = (await im.toByteData())!.buffer.asUint8List();
  return (data, w, h);
}

/// 사각형 안 그려진(불투명) 점 수.
int inked((Uint8List, int, int) r, Rect box) {
  final (px, w, h) = r;
  var n = 0;
  for (var y = math.max(0, box.top.floor()); y < math.min(h, box.bottom.ceil()); y++) {
    for (var x = math.max(0, box.left.floor()); x < math.min(w, box.right.ceil()); x++) {
      if (px[(y * w + x) * 4 + 3] > 30) n++;
    }
  }
  return n;
}

void main() {
  group('얼굴 자세', () {
    test('두 눈 사이가 기준 길이, 눈 이름이 바뀌어 와도 화면 왼쪽 눈이 eyeL', () {
      final p = FacePose.of(testFace(swapEyes: true), const Size(400, 400))!;
      expect(p.s, closeTo(80, 0.5));
      expect(p.eyeL.dx, lessThan(p.eyeR.dx));
      expect(p.roll, closeTo(0, 1e-6));
      expect(p.crown.dy, lessThan(p.headTop.dy), reason: '정수리는 얼굴 테두리 맨 위보다 위');
      expect(p.noseTip.dy, greaterThan(p.mid.dy));
      expect(p.mouth.dy, greaterThan(p.noseTip.dy));
      expect(p.cheekL.dx, lessThan(p.cheekR.dx));
      expect(p.sideL, closeTo(1, 0.05));
      expect(p.sideR, closeTo(1, 0.05));
    });

    test('고개를 기울이면 기울기가 그만큼, 아래 방향도 같이 돈다', () {
      final p = FacePose.of(testFace(tilt: 0.3), const Size(400, 400))!;
      expect(p.roll, closeTo(0.3, 0.01));
      expect(p.v.dx, closeTo(-math.sin(0.3), 0.01));
    });

    test('눈 윤곽이 없으면 자세 없음 (그리지 않는다)', () {
      expect(
        FacePose.of(const FaceGeometry(oval: [], leftEye: [], rightEye: []), const Size(10, 10)),
        isNull,
      );
    });

    test('얼굴이 한쪽으로 돌면 (눈이 테두리 한쪽으로 치우치면) 그쪽 볼 부품을 좁힌다', () {
      final f = testFace();
      final turned = FaceGeometry(
        oval: [for (final p in f.oval) Offset(p.dx < 0.5 ? 0.5 - (0.5 - p.dx) * 0.6 : p.dx, p.dy)],
        leftEye: f.leftEye,
        rightEye: f.rightEye,
      );
      final p = FacePose.of(turned, const Size(400, 400))!;
      expect(p.sideL, lessThan(0.8));
      expect(p.sideR, greaterThan(p.sideL));
    });
  });

  group('흔들림 줄이기', () {
    test('같은 얼굴은 앞 점 쪽으로 섞고, 잠깐 안 보이면 붙잡고 있다가 지운다', () {
      final s = FaceSmoother();
      final a = testFace();
      final b = testFace(cx: 0.52);
      expect(s.push([a], Duration.zero).single, a);
      final mixed = s.push([b], const Duration(milliseconds: 30)).single;
      final x = FaceGeometry.meanOf(mixed.leftEye).dx;
      expect(x, greaterThan(FaceGeometry.meanOf(a.leftEye).dx));
      expect(x, lessThan(FaceGeometry.meanOf(b.leftEye).dx));
      expect(s.push(const [], const Duration(milliseconds: 300)), isNotEmpty, reason: '잠깐은 그대로');
      expect(s.push(const [], const Duration(milliseconds: 600)), isEmpty);
    });

    test('멀리 떨어진 얼굴은 섞지 않는다 (다른 사람)', () {
      final s = FaceSmoother()..push([testFace(cx: 0.25)], Duration.zero);
      final far = testFace(cx: 0.75);
      expect(s.push([far], const Duration(milliseconds: 30)).single, far);
    });
  });

  group('효과 부품', () {
    test('모든 얼굴 효과에 그릴 부품이 있다', () {
      for (final e in builtInFaceEffects) {
        expect(canDrawFaceEffect(e), isTrue, reason: e.id);
        expect(facePartsOf(e), isNotEmpty, reason: e.id);
      }
    });

    test('반짝이 양은 효과 값을 따르고, 0 이면 반짝이를 안 그린다 · 별빛은 sparkle 효과만', () {
      final e = builtInFaceEffects.firstWhere((e) => e.id == 'glitter_tears');
      final g = facePartsOf(e).whereType<Glitter>().single;
      expect(g.amount, e.glitter / 100);
      expect(g.flares, e.sparkle);
      expect(facePartsOf(e, glitter: 30).whereType<Glitter>().single.amount, 0.3);
      expect(facePartsOf(e, glitter: 0).whereType<Glitter>(), isEmpty);
      final plain = builtInFaceEffects.firstWhere((e) => e.glitter == 0);
      expect(facePartsOf(plain).whereType<Glitter>(), isEmpty);
    });
  });

  group('그리기', () {
    testWidgets('고양이: 귀는 머리 위, 코는 코끝 — 얼굴 없으면 아무것도 안 그린다', (tester) async {
      final cat = facePartsOf(builtInFaceEffects.firstWhere((e) => e.id == 'cat'));
      final face = testFace();
      final pose = FacePose.of(face, const Size(400, 400))!;
      final out = await tester.runAsync(() => render(cat, [face]));
      final none = await tester.runAsync(() => render(cat, const []));
      final top = pose.crown.dy;
      expect(
        inked(out!, Rect.fromLTRB(80, top - 70, 320, top + 20)),
        greaterThan(800),
        reason: '귀',
      );
      expect(
        inked(out, Rect.fromCenter(center: pose.noseTip, width: 30, height: 24)),
        greaterThan(150),
        reason: '코',
      );
      expect(inked(none!, const Rect.fromLTWH(0, 0, 400, 400)), 0);
    });

    testWidgets('안경은 두 눈 위, 기울이면 같이 기운다', (tester) async {
      final glasses = facePartsOf(builtInFaceEffects.firstWhere((e) => e.id == 'glasses_clear'));
      final straight = await tester.runAsync(() => render(glasses, [testFace()]));
      final tilted = await tester.runAsync(() => render(glasses, [testFace(tilt: 0.35)]));
      final p = FacePose.of(testFace(), const Size(400, 400))!;
      expect(
        inked(straight!, Rect.fromCenter(center: p.mid, width: 200, height: 80)),
        greaterThan(400),
      );
      // 기울이면 오른쪽 렌즈가 아래로 내려온다 — 바로 선 안경엔 없던 자리에 그려진다.
      final r = Rect.fromCenter(center: p.eyeR + const Offset(0, 44), width: 60, height: 16);
      expect(inked(straight, r), 0);
      expect(inked(tilted!, r), greaterThan(40));
    });

    testWidgets('효과마다 다른 그림 (같은 얼굴)', (tester) async {
      final face = testFace();
      final shots = <Uint8List>[];
      await tester.runAsync(() async {
        for (final e in builtInFaceEffects) {
          shots.add((await render(facePartsOf(e), [face])).$1);
        }
      });
      for (var i = 0; i < shots.length; i++) {
        for (var j = i + 1; j < shots.length; j++) {
          var diff = 0;
          for (var k = 3; k < shots[i].length; k += 4 * 7) {
            if ((shots[i][k] - shots[j][k]).abs() > 30) diff++;
          }
          expect(
            diff,
            greaterThan(50),
            reason: '${builtInFaceEffects[i].id} vs ${builtInFaceEffects[j].id}',
          );
        }
      }
    });

    testWidgets('반짝이는 시각에 따라 밝기가 바뀐다 (자리는 그대로)', (tester) async {
      final e = builtInFaceEffects.firstWhere((e) => e.id == 'glitter_tears');
      final a = await tester.runAsync(() => render(facePartsOf(e), [testFace()]));
      final b = await tester.runAsync(() => render(facePartsOf(e), [testFace()], t: 0.37));
      final again = await tester.runAsync(() => render(facePartsOf(e), [testFace()]));
      expect(a!.$1, again!.$1, reason: '같은 시각이면 똑같이 (프레임마다 흔들리지 않게)');
      expect(a.$1, isNot(b!.$1));
    });
  });

  testWidgets('저장기는 효과 다음에 얼굴 효과를 결과 그림 위에 그린다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('bc_fx');
    addTearDown(() => dir.deleteSync(recursive: true));
    final src = '${dir.path}/src.png';
    File(src).writeAsBytesSync(
      img.encodePng(img.Image(width: 200, height: 100)..clear(img.ColorRgb8(10, 10, 10))),
    );
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(
          sourcePath: src,
          plan: RenderPlan.build(EditStack.empty),
          outPath: out,
          format: ImageFormat.png,
        ),
        overlay: (canvas, size) {
          expect(size, const Size(200, 100));
          canvas.drawRect(
            const Rect.fromLTWH(150, 0, 50, 100),
            Paint()..color = const Color(0xFFFF0000),
          );
        },
      ),
    );
    final im = img.decodePng(File(out).readAsBytesSync())!;
    expect(im.getPixel(175, 50).r, 255);
    expect(im.getPixel(20, 50).r, lessThan(40));
  });
}
