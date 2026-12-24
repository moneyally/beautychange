// 잡티 찾기·지우기 눈 확인 (전체 시험에 안 들어감).
//   FACES_JSON=/path/faces3.json flutter test test_shots/blemish_test.dart → test_shots/out/blemish.png
// 칸: 원본 | 원본에서 찾은 것(오탐 확인) | 가짜 잡티 얹음 | 찾은 자리 | 지운 결과(세기 60)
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
    innerUpperLip: p('innerUpperLip'),
    innerLowerLip: p('innerLowerLip'),
    leftBrowBottom: p('leftBrowBottom'),
    rightBrowBottom: p('rightBrowBottom'),
  );
}

Future<ui.Image> _draw(int w, int h, void Function(ui.Canvas c) f) {
  final rec = ui.PictureRecorder();
  f(ui.Canvas(rec));
  return rec.endRecording().toImage(w, h);
}

void main() {
  final path = Platform.environment['FACES_JSON'];
  final only = Platform.environment['ONLY'];
  testWidgets('잡티', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .where((s) => (s['faces'] as List).isNotEmpty)
          .where((s) => only == null || (s['file'] as String).contains(only))
          .toList();
      const cell = 320.0;
      const cols = 5;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (ri, shot) in shots.indexed) {
        final src = (await (await ui.instantiateImageCodec(
          File(shot['file'] as String).readAsBytesSync(),
        )).getNextFrame()).image;
        final w = src.width;
        final h = src.height;
        final f = _geom(((shot['faces'] as List).first as Map)['geom'] as Map<String, dynamic>);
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
          width: box.longestSide * 1.05,
          height: box.longestSide * 1.05,
        );
        // 가짜 잡티: 볼·이마·턱에 붉고 조금 진한 작은 점 12개.
        final rnd = math.Random(ri + 7);
        final fake = <Offset>[];
        final cx = box.center.dx;
        final fw = box.width;
        final fh = box.height;
        final zones = [
          Rect.fromLTWH(cx - fw * 0.36, box.top + fh * 0.55, fw * 0.16, fh * 0.15),
          Rect.fromLTWH(cx + fw * 0.20, box.top + fh * 0.55, fw * 0.16, fh * 0.15),
          Rect.fromLTWH(cx - fw * 0.18, box.top + fh * 0.12, fw * 0.36, fh * 0.1),
          Rect.fromLTWH(cx - fw * 0.12, box.top + fh * 0.88, fw * 0.24, fh * 0.06),
        ];
        for (final z in zones) {
          for (var i = 0; i < 3; i++) {
            fake.add(
              Offset(z.left + rnd.nextDouble() * z.width, z.top + rnd.nextDouble() * z.height),
            );
          }
        }
        final spotR = fw * 0.012;
        final moles = [
          Offset(cx - fw * 0.05, box.top + fh * 0.72),
          Offset(cx + fw * 0.28, box.top + fh * 0.4),
        ];
        final dotted = await _draw(w, h, (cc) {
          cc.drawImage(src, Offset.zero, Paint());
          for (final p in fake) {
            cc.drawCircle(
              p,
              spotR * (0.7 + rnd.nextDouble() * 0.8),
              Paint()
                ..color = const Color(0x669A3A32)
                ..maskFilter = MaskFilter.blur(BlurStyle.normal, spotR * 0.5),
            );
          }
          // 점 두 개 (남아야 한다).
          for (final p in moles) {
            cc.drawCircle(p, spotR * 0.8, Paint()..color = const Color(0xE6503628));
          }
        });
        Future<List<Blemish>> find(ui.Image im) async {
          final px = (await im.toByteData())!.buffer.asUint8List();
          return blemishesIn(px, w, h, f);
        }

        final clean = await find(src);
        final found = await find(dotted);
        final spots = const Heal(auto: 0.6).spotsFor([f.withMarks(blemishes: found)]);
        final healed = await healImage(dotted, RestoreJob(spots: spots));
        Future<ui.Image> marked(ui.Image im, List<Blemish> bs) => _draw(w, h, (cc) {
          cc.drawImage(im, Offset.zero, Paint());
          for (final b in bs) {
            final strong = b.score >= blemishThreshold(0.6);
            cc.drawCircle(
              Offset(b.x * w, b.y * h),
              b.r * math.min(w, h),
              Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = fw * 0.004
                ..color = strong ? const Color(0xFF00FF66) : const Color(0xFFFFCC00),
            );
          }
        });
        final row = [src, await marked(src, clean), dotted, await marked(dotted, found), healed];
        for (final (ci, im) in row.indexed) {
          c.drawImageRect(
            im,
            crop,
            Rect.fromLTWH(ci * cell, ri * cell, cell, cell),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
        final hit = fake
            .where(
              (p) => found.any(
                (b) =>
                    (Offset(b.x * w, b.y * h) - p).distance < spotR * 2.5 &&
                    b.score >= blemishThreshold(0.6),
              ),
            )
            .length;
        final moleHit = moles
            .where((p) => found.any((b) => (Offset(b.x * w, b.y * h) - p).distance < spotR * 2))
            .length;
        // 눈 확인용 숫자 (전체 시험에 안 들어가는 파일).
        // ignore: avoid_print
        print(
          '${(shot['file'] as String).split('/').last}: 원본 찾음 ${clean.length} (세기60 ${clean.where((b) => b.score >= blemishThreshold(0.6)).length}) · 가짜 ${fake.length} 중 $hit 잡음 · 전체 ${found.length} · 점 오인 $moleHit',
        );
      }
      final out = await rec.endRecording().toImage(
        (cell * cols).round(),
        (cell * shots.length).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/blemish.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
