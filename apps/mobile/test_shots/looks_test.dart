// 필터·효과를 묶은 '카메라' 느낌을 실제 저장 코드로 뽑는다 (전체 시험에 안 들어감).
//   LOOKS=looks.json OUT=/폴더 flutter test test_shots/looks_test.dart
// looks.json = [{"out":"이름","photo":"경로","ops":{"filter.lut":{"filter":"film_warm","amount":100}}}]
import 'dart:convert';
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'shot_kit.dart';

void main() {
  final list = Platform.environment['LOOKS'];
  final dir = Platform.environment['OUT'] ?? 'test_shots/out';
  setUpAll(shotFonts);

  testWidgets('느낌 묶음', skip: list == null, (tester) async {
    await tester.runAsync(() async {
      final exporter = DartExporter();
      for (final look in jsonDecode(File(list!).readAsStringSync()) as List) {
        final m = look as Map<String, dynamic>;
        final src = File('$dir/${m['out']}_src.png')
          ..writeAsBytesSync(
            img.encodePng(img.decodeWebP(File(m['photo'] as String).readAsBytesSync())!),
          );
        await src.setLastModified(DateTime(2026, 12, 25));
        final t = DateTime(2026, 12, 25);
        final stack = (m['ops'] as Map<String, dynamic>).entries.fold(
          EditStack.empty,
          (s, e) => s.apply(
            EditOp(id: e.key, type: e.key, params: e.value as Map<String, dynamic>, createdAt: t),
          ),
        );
        await exporter.export(
          ExportRequest(
            sourcePath: src.path,
            plan: RenderPlan.build(stack),
            outPath: '$dir/${m['out']}.png',
            format: ImageFormat.png,
          ),
        );
        src.deleteSync();
      }
    });
  });
}
