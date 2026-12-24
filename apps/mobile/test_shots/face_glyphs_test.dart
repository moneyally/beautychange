// 얼굴 부위 아이콘 눈 확인 (전체 시험에 안 들어감): flutter test test_shots/face_glyphs_test.dart → test_shots/out/glyphs.png
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/face_glyphs.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('아이콘', (tester) async {
    await tester.runAsync(() async {
      const cell = 120.0;
      final rec = ui.PictureRecorder();
      final c = ui.Canvas(rec)..drawColor(const Color(0xFFFFFFFF), BlendMode.src);
      for (final (i, draw) in faceGlyphs.values.indexed) {
        c
          ..save()
          ..translate((i % 8) * cell + 12, (i ~/ 8) * cell + 12)
          ..scale(4);
        draw(FaceGlyphPen(c, const Color(0xFF1A1A1E)));
        c.restore();
      }
      final out = await rec.endRecording().toImage(960, 360);
      final png = await out.toByteData(format: ui.ImageByteFormat.png);
      Directory('test_shots/out').createSync(recursive: true);
      File('test_shots/out/glyphs.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  });
}
