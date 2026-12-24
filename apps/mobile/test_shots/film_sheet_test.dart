// 필름 필터 눈 확인용 (전체 시험에 안 들어감): FILTERS=film_gray,film_clear flutter test test_shots/film_sheet_test.dart
// 결과: test_shots/out/film_<사진>_<필터>.png (저장소에 안 넣음). 앱 저장과 같은 길(DartExporter)로 굽는다.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 얼굴을 안 찾는다 — 피부 색 범위 보호만 걸린 모습 (마스크가 없는 기기와 같다).
class _NoFace implements FaceLocator {
  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => const [];
}

void main() {
  final want = Platform.environment['FILTERS']?.split(',');
  final photos =
      Platform.environment['PHOTOS']?.split(',') ??
      const [
        'assets/samples/people_03.webp',
        'assets/samples/people_09.webp',
        'assets/ai_covers/cafe_snap.webp',
        'assets/samples/scenery_city.webp',
      ];
  testWidgets('필름 모음', (tester) async {
    final dir = Directory('test_shots/out')..createSync(recursive: true);
    final exporter = DartExporter(faces: FaceStore(_NoFace()));
    final filters = builtInFilters.where((f) => want?.contains(f.id) ?? f.category == 'film');
    for (final path in photos) {
      final name = path.split('/').last.split('.').first;
      final src = '${dir.path}/film_${name}_0.png';
      final webp = img.decodeWebP(File(path).readAsBytesSync())!;
      File(src).writeAsBytesSync(img.encodePng(img.copyResize(webp, width: 480)));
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
              outPath: '${dir.path}/film_${name}_${f.id}.png',
              format: ImageFormat.png,
            ),
          ),
        );
      }
    }
  });
}
