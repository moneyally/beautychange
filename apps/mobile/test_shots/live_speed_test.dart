// ignore_for_file: avoid_print — 재기만 하는 도구라 숫자를 바로 찍는다.
// 실시간 렌더러 속도 재기 (전체 시험에 안 들어감): flutter test test_shots/live_speed_test.dart
import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets('속도', (tester) async {
    final dir = Directory.systemTemp.createTempSync('speed');
    final src = '${dir.path}/big.jpg';
    final big = img.Image(width: 4032, height: 3024);
    for (final p in big) {
      p
        ..r = (p.x * 255 ~/ 4032)
        ..g = (p.y * 255 ~/ 3024)
        ..b = 128;
    }
    File(src).writeAsBytesSync(img.encodeJpg(big, quality: 90));
    final f = builtInFilters.first;
    final luts = LutCache();
    await tester.runAsync(() async {
      var sw = Stopwatch()..start();
      final lut = await luts.table(f.id);
      print('LUT 읽기 ${sw.elapsedMilliseconds}ms');
      sw = Stopwatch()..start();
      final preview = await decodePhoto(src, maxLongEdge: LivePhoto.previewLongEdge);
      print('미리보기 풀기 ${preview.width}x${preview.height} ${sw.elapsedMilliseconds}ms');
      final small = await decodePhoto(src, maxLongEdge: LivePhoto.quickLongEdge);
      sw = Stopwatch()..start();
      await bakeLut(small, lut);
      print('필터 먼저 보여 주기(작은 그림) ${sw.elapsedMilliseconds}ms');
      for (var i = 0; i < 3; i++) {
        sw = Stopwatch()..start();
        await bakeLut(preview, lut);
        print('필터 굽기(미리보기) ${sw.elapsedMilliseconds}ms');
      }
      sw = Stopwatch()..start();
      for (var i = 0; i < 60; i++) {
        LiveRecipe.from(RenderPlan.build(EditStack.empty.apply(
          EditOp(id: 'a', type: 'adjust.basic', params: {'brightness': i - 30, 'contrast': 10}, createdAt: DateTime(2026)),
        )));
      }
      print('슬라이더 한 칸 계산(평균) ${(sw.elapsedMicroseconds / 60).toStringAsFixed(0)}µs');
      var stack = EditStack.empty;
      for (final (t, p) in [
        ('filter.lut', {'filter': f.id, 'amount': 80}),
        ('adjust.basic', {'brightness': 10}),
      ]) {
        stack = stack.apply(EditOp(id: t, type: t, params: p, createdAt: DateTime(2026)));
      }
      sw = Stopwatch()..start();
      final r = await DartExporter(luts: luts).export(
        ExportRequest(sourcePath: src, plan: RenderPlan.build(stack), outPath: '${dir.path}/out.jpg'),
      );
      print('저장 ${r.width}x${r.height} ${sw.elapsedMilliseconds}ms');
    });
    dir.deleteSync(recursive: true);
  });
}
