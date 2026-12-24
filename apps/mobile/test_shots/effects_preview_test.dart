// 필터 효과(반짝이·그레인·빛번짐) 눈 확인용 (전체 시험에 안 들어감): flutter test test_shots/effects_preview_test.dart
// 결과: test_shots/out/fx_*.png (저장소에 안 넣음). 얼굴 윤곽은 손으로 찍은 값 (여긴 ML Kit 이 안 돈다).
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

class _HandFace implements FaceLocator {
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async {
    // face_tilted.webp (1200×800, 가상 인물): 얼굴이 시계 반대로 약 15° 기울어 있다.
    const cx = 900.0;
    const cy = 278.0;
    const a = 125.0;
    const b = 160.0;
    const ax = (0.963, -0.268);
    const dn = (0.268, 0.963);
    ui.Offset p(double x, double y) => ui.Offset(x / 1200, y / 800);
    ui.Offset at(double t) => p(
      cx + ax.$1 * a * math.sin(t) + dn.$1 * b * math.cos(t),
      cy + ax.$2 * a * math.sin(t) + dn.$2 * b * math.cos(t),
    );
    List<ui.Offset> eye(double x, double y) => [
      for (var i = 0; i < 16; i++)
        p(x + 24 * math.cos(i * math.pi / 8), y + 10 * math.sin(i * math.pi / 8)),
    ];
    return [
      FaceGeometry(
        oval: [for (var i = 0; i < 36; i++) at(i * math.pi / 18)],
        leftEye: eye(812, 240),
        rightEye: eye(925, 208),
        mouth: [for (var i = 0; i <= 8; i++) p(872 + i * 11.0, 370 - i * 3.0)],
      ),
    ];
  }
}

void main() {
  testWidgets('효과 필터', (tester) async {
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final webp = img.decodeWebP(File('test_shots/face_tilted.webp').readAsBytesSync())!;
    final src = '${dir.path}/fx_src.png';
    File(src).writeAsBytesSync(img.encodePng(webp));
    final exporter = DartExporter(faces: FaceStore(_HandFace()));
    final filters = builtInFilters.where((f) => f.effects.isNotEmpty).toList();
    for (final f in filters) {
      final stack = EditStack.empty.apply(
        EditOp(
          id: '0',
          type: 'filter.lut',
          params: {'filter': f.id, 'amount': f.rearIntensity},
          createdAt: DateTime(2026),
        ),
      );
      await tester.runAsync(
        () => exporter.export(
          ExportRequest(
            sourcePath: src,
            plan: RenderPlan.build(stack),
            outPath: '${dir.path}/fx_${f.id}.png',
            format: ImageFormat.png,
          ),
        ),
      );
    }
  });
}
