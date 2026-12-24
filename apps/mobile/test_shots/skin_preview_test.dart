// 피부 보정 눈 확인용 (전체 시험에 안 들어감): flutter test test_shots/skin_preview_test.dart
// 결과: test_shots/out/skin_*.png (저장소에 안 넣음).
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets('피부 보정 전후', (tester) async {
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final webp = img.decodeWebP(File('test_shots/face_tilted.webp').readAsBytesSync())!;
    final src = '${dir.path}/skin_src.png';
    File(src).writeAsBytesSync(img.encodePng(webp));
    for (final (name, ops) in [
      ('before', <(String, Map<String, Object?>)>[]),
      (
        'smooth',
        [
          ('skin.smooth', <String, Object?>{'amount': 80, 'texture': 35}),
        ],
      ),
      (
        'all',
        [
          ('skin.smooth', <String, Object?>{'amount': 80, 'texture': 35}),
          ('skin.tone', <String, Object?>{'warmth': 10, 'brightness': 25}),
          ('skin.shine', <String, Object?>{'amount': 80}),
        ],
      ),
    ]) {
      var stack = EditStack.empty;
      for (final (i, (t, p)) in ops.indexed) {
        stack = stack.apply(EditOp(id: '$i', type: t, params: p, createdAt: DateTime(2026)));
      }
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: RenderPlan.build(stack),
            outPath: '${dir.path}/skin_$name.png',
            format: ImageFormat.png,
          ),
        ),
      );
    }
  });
}
