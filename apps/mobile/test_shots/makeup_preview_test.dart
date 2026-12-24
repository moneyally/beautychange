// 화장 눈 확인 (전체 시험에 안 들어감). 얼굴 점은 face_fx_side_test 와 같은 MediaPipe → ML Kit 윤곽 모양 JSON.
//   FACES_JSON=/path/faces2.json flutter test test_shots/makeup_preview_test.dart → test_shots/out/makeup.png
// 칸: 원본 · 립(매트) · 립(촉촉) · 립(그라데이션) · 블러셔 · 섀도+눈썹 · 렌즈 · 눈 밑 · 치아 · 컨투어 · 전부
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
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

const _rose = Color(0xFFC8506A);
const _cherry = Color(0xFFB0233F);
const _coral = Color(0xFFE86A5A);

final _looks = <MakeupRecipe>[
  MakeupRecipe.none,
  const MakeupRecipe(lip: MakeupPart(_cherry, 0.7)),
  const MakeupRecipe(lip: MakeupPart(_coral, 0.7), lipFinish: LipFinish.glossy),
  const MakeupRecipe(lip: MakeupPart(_cherry, 0.8), lipFinish: LipFinish.gradient),
  const MakeupRecipe(blush: MakeupPart(Color(0xFFF08C8C), 0.6)),
  const MakeupRecipe(
    shadow: MakeupPart(Color(0xFFB07A68), 0.7),
    brow: MakeupPart(Color(0xFF4A3A32), 0.6),
  ),
  const MakeupRecipe(lens: MakeupPart(Color(0xFF8A6A4A), 0.7)),
  const MakeupRecipe(darkCircle: 1),
  const MakeupRecipe(teeth: 1),
  const MakeupRecipe(contourShade: 1, contourHighlight: 1),
  const MakeupRecipe(eyeliner: MakeupStyle('wing', 1), lashes: MakeupStyle('volume', 1)),
  const MakeupRecipe(eyeliner: MakeupStyle('puppy', 0.8), lashes: MakeupStyle('lower', 0.8)),
  const MakeupRecipe(glitter: GlitterLook('eyelid', Color(0xFFF2D4A8), 0.8, 0.4)),
  const MakeupRecipe(glitter: GlitterLook('under_eye', Color(0xFFF7B6C8), 0.7, 0.3)),
  const MakeupRecipe(
    lip: MakeupPart(_rose, 0.6),
    lipFinish: LipFinish.glossy,
    blush: MakeupPart(Color(0xFFF08C8C), 0.45),
    shadow: MakeupPart(Color(0xFFB07A68), 0.5),
    brow: MakeupPart(Color(0xFF4A3A32), 0.4),
    lens: MakeupPart(Color(0xFF6B4A3A), 0.4),
  ),
];

void main() {
  final path = Platform.environment['FACES_JSON'];
  final only = Platform.environment['ONLY'];
  testWidgets('가상 얼굴에 화장', skip: path == null, (tester) async {
    await tester.runAsync(() async {
      final shots = (jsonDecode(File(path!).readAsStringSync()) as List)
          .cast<Map<String, dynamic>>()
          .where((s) => (s['faces'] as List).isNotEmpty)
          .where((s) => only == null || (s['file'] as String).contains(only))
          .toList();
      final cell = double.parse(Platform.environment['CELL'] ?? '220');
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (ri, shot) in shots.indexed) {
        final bytes = File(shot['file'] as String).readAsBytesSync();
        final src = (await (await ui.instantiateImageCodec(bytes)).getNextFrame()).image;
        final size = Size(src.width.toDouble(), src.height.toDouble());
        final px = (await src.toByteData())!.buffer.asUint8List();
        final faces = [
          for (final f in shot['faces'] as List)
            () {
              final g = _geom((f as Map)['geom'] as Map<String, dynamic>);
              final covered = lipsCoveredIn(px, src.width, src.height, g);
              // 눈 확인 도구라 판정을 터미널에 찍는다.
              // ignore: avoid_print
              print('${(shot['file'] as String).split('/').last} 입술 가림 $covered');
              final teeth = covered ? null : teethMaskIn(px, src.width, src.height, g);
              // 눈 확인 도구라 판정을 터미널에 찍는다.
              // ignore: avoid_print
              print('  치아 ${teeth == null ? '안 보임' : '보임'}');
              return g.withMarks(lipsCovered: covered, teeth: teeth);
            }(),
        ];
        final f = faces[int.parse(Platform.environment['FACE'] ?? '0').clamp(0, faces.length - 1)];
        final xs = f.oval.map((p) => p.dx * size.width);
        final ys = f.oval.map((p) => p.dy * size.height);
        final box = Rect.fromLTRB(
          xs.reduce((a, b) => a < b ? a : b),
          ys.reduce((a, b) => a < b ? a : b),
          xs.reduce((a, b) => a > b ? a : b),
          ys.reduce((a, b) => a > b ? a : b),
        );
        final side = box.longestSide * 1.15;
        final crop = Rect.fromCenter(center: box.center, width: side, height: side);
        for (final (ci, look) in _looks.indexed) {
          // 사진 크기 그대로 그린 뒤 얼굴 칸만 잘라 붙인다 (저장과 같은 크기 기준).
          final r2 = ui.PictureRecorder();
          final c2 = ui.Canvas(r2)..drawImage(src, Offset.zero, Paint());
          paintMakeup(
            c2,
            size,
            look,
            faces,
            baseW: src.width,
            baseH: src.height,
            toOut: (x, y) => Offset(x * size.width, y * size.height),
          );
          final img = await r2.endRecording().toImage(src.width, src.height);
          c.drawImageRect(
            img,
            crop,
            Rect.fromLTWH(ci * cell, ri * cell, cell, cell),
            Paint()..filterQuality = FilterQuality.high,
          );
        }
      }
      final out = await rec.endRecording().toImage(
        (cell * _looks.length).round(),
        (cell * shots.length).round(),
      );
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/makeup.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
