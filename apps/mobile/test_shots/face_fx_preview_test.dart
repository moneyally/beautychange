// 얼굴 효과 눈 확인용 (전체 시험에 안 들어감): 견본 얼굴에 효과 전부 → test_shots/out/face_fx_<묶음>.png (저장소에 안 넣음).
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:ui' show Offset, Rect, Size;

import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('얼굴 효과 전부를 견본 얼굴에 그려 묶음마다 한 장으로', (tester) async {
    await tester.runAsync(() async {
      await FxLight.load();
      final c = ProviderContainer();
      addTearDown(c.dispose);
      final on = await c.read(faceModelProvider.future);
      final w = on.image.width * 2;
      final h = on.image.height * 2;
      const cell = 420.0;
      const cols = 5;
      for (final group in builtInFaceEffectGroups) {
        final effects = builtInFaceEffects.where((e) => e.group == group.id).toList();
        final rec = ui.PictureRecorder();
        final sheet = ui.Canvas(rec);
        for (final (i, e) in effects.indexed) {
          final r = ui.PictureRecorder();
          final cc = ui.Canvas(r)
            ..scale(2)
            ..drawImage(on.image, Offset.zero, ui.Paint());
          paintFaceFx(cc, Size(w / 2, h / 2), [on.face], faceFxOf(e), t: 0.3);
          final img = await r.endRecording().toImage(w, h);
          sheet.drawImageRect(
            img,
            Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
            Rect.fromLTWH((i % cols) * cell, (i ~/ cols) * cell, cell, cell),
            ui.Paint()..filterQuality = ui.FilterQuality.medium,
          );
        }
        final rows = (effects.length + cols - 1) ~/ cols;
        final out = await rec.endRecording().toImage((cols * cell).toInt(), (rows * cell).toInt());
        final png = await out.toByteData(format: ui.ImageByteFormat.png);
        Directory('test_shots/out').createSync(recursive: true);
        File(
          'test_shots/out/face_fx_${group.id}.png',
        ).writeAsBytesSync(png!.buffer.asUint8List());
      }
    });
  });
}
