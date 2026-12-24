// 아이라인·속눈썹 모양 눈 확인 (전체 시험에 안 들어감) → test_shots/out/eye_debug.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

import '../test/support/face_fixture.dart';

void main() {
  testWidgets('민 피부에 아이라인·속눈썹', (tester) async {
    await tester.runAsync(() async {
      const looks = [
        MakeupRecipe(eyeliner: MakeupStyle('natural', 1)),
        MakeupRecipe(eyeliner: MakeupStyle('wing', 1)),
        MakeupRecipe(eyeliner: MakeupStyle('puppy', 1)),
        MakeupRecipe(lashes: MakeupStyle('natural', 1)),
        MakeupRecipe(lashes: MakeupStyle('volume', 1)),
        MakeupRecipe(lashes: MakeupStyle('lower', 1)),
      ];
      const size = 600.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec);
      for (final (i, look) in looks.indexed) {
        final r2 = ui.PictureRecorder();
        final c2 = ui.Canvas(r2)..drawColor(const Color(0xFFE8C8B4), BlendMode.src);
        paintMakeup(
          c2,
          const Size(size, size),
          look,
          [testFace()],
          baseW: 600,
          baseH: 600,
          toOut: (x, y) => Offset(x * size, y * size),
        );
        final im = await r2.endRecording().toImage(600, 600);
        c.drawImageRect(
          im,
          const Rect.fromLTWH(150, 200, 300, 150),
          Rect.fromLTWH(0, i * 150.0, 300, 150),
          Paint(),
        );
      }
      final out = await rec.endRecording().toImage(300, 900);
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/eye_debug.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
