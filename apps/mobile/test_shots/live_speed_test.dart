// ignore_for_file: avoid_print — 재기만 하는 도구라 숫자를 바로 찍는다.
// 실시간 렌더러 속도 재기 (전체 시험에 안 들어감): flutter test test_shots/live_speed_test.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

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
        LiveRecipe.from(
          RenderPlan.build(
            EditStack.empty.apply(
              EditOp(
                id: 'a',
                type: 'adjust.basic',
                params: {'brightness': i - 30, 'contrast': 10},
                createdAt: DateTime(2026),
              ),
            ),
          ),
        );
      }
      print('슬라이더 한 칸 계산(평균) ${(sw.elapsedMicroseconds / 60).toStringAsFixed(0)}µs');
      // 막대 한 번 = 그 계획으로 미리보기 한 장 다시 그리기. 시험 환경은 GPU 없이 CPU 로 그린다(폰보다 느림).
      Future<void> frames(String name, Map<String, Object?> Function(int i) params) async {
        final program = await liveToneProgram();
        final out = LiveRecipe.from(RenderPlan.build(EditStack.empty))
            .outputSize(preview.width, preview.height);
        final times = <int>[];
        for (var i = 0; i < 30; i++) {
          final r = LiveRecipe.from(
            RenderPlan.build(
              EditStack.empty.apply(
                EditOp(id: 'a', type: 'adjust.basic', params: params(i), createdAt: DateTime(2026)),
              ),
            ),
          );
          final w = Stopwatch()..start();
          final rec = ui.PictureRecorder();
          final c = Canvas(rec);
          if (r.hasTone && program != null) {
            final t = toneInputsSync(preview, null, r, out.w, out.h);
            paintTone(c, program, t.$1, t.$2, r.tone, out.w, out.h);
          } else {
            paintRecipe(c, Size(out.w.toDouble(), out.h.toDouble()), preview, null, r);
          }
          final pic = rec.endRecording();
          final image = pic.toImageSync(out.w, out.h);
          await image.toByteData(); // 다 그려질 때까지 기다린다.
          times.add(w.elapsedMicroseconds);
          image.dispose();
          pic.dispose();
        }
        times.sort();
        print(
          '$name 한 장 다시 그리기: 가운데 ${(times[15] / 1000).toStringAsFixed(1)}ms, 느린 쪽 ${(times[27] / 1000).toStringAsFixed(1)}ms',
        );
      }

      // 고친 뒤: 톤 막대는 밑그림·흐린 그림을 한 번 만들고 셰이더만 다시 (LivePhoto 와 같은 길).
      Future<void> toneOnly(
        String name,
        Map<String, Object?> Function(int i) params, {
        ui.Image? source,
      }) async {
        final src = source ?? preview;
        final program = (await liveToneProgram())!;
        final first = LiveRecipe.from(
          RenderPlan.build(
            EditStack.empty.apply(
              EditOp(id: 'a', type: 'adjust.basic', params: params(1), createdAt: DateTime(2026)),
            ),
          ),
        );
        final out = first.outputSize(src.width, src.height);
        final inputs = toneInputsSync(src, null, first, out.w, out.h);
        final times = <int>[];
        for (var i = 0; i < 30; i++) {
          final r = LiveRecipe.from(
            RenderPlan.build(
              EditStack.empty.apply(
                EditOp(id: 'a', type: 'adjust.basic', params: params(i), createdAt: DateTime(2026)),
              ),
            ),
          );
          final w = Stopwatch()..start();
          final rec = ui.PictureRecorder();
          paintTone(Canvas(rec), program, inputs.$1, inputs.$2, r.tone, out.w, out.h);
          final pic = rec.endRecording();
          final image = pic.toImageSync(out.w, out.h);
          await image.toByteData();
          times.add(w.elapsedMicroseconds);
          image.dispose();
          pic.dispose();
        }
        times.sort();
        print(
          '$name (고친 뒤) 한 장: 가운데 ${(times[15] / 1000).toStringAsFixed(1)}ms, 느린 쪽 ${(times[27] / 1000).toStringAsFixed(1)}ms',
        );
      }

      await toneOnly('하이라이트 막대', (i) => {'highlights': i + 1});
      await toneOnly('선명도 막대', (i) => {'clarity': i + 1});
      await toneOnly('하이라이트 막대 끄는 중(작은 그림)', (i) => {'highlights': i + 1}, source: small);
      await toneOnly('선명도 막대 끄는 중(작은 그림)', (i) => {'clarity': i + 1}, source: small);
      await frames('밝기 막대', (i) => {'brightness': i - 15});
      await frames('하이라이트 막대', (i) => {'highlights': i - 15});
      await frames('선명도 막대', (i) => {'clarity': i - 15});
      var stack = EditStack.empty;
      for (final (t, p) in [
        ('filter.lut', {'filter': f.id, 'amount': 80}),
        ('adjust.basic', {'brightness': 10}),
      ]) {
        stack = stack.apply(EditOp(id: t, type: t, params: p, createdAt: DateTime(2026)));
      }
      sw = Stopwatch()..start();
      final r = await DartExporter(luts: luts).export(
        ExportRequest(
          sourcePath: src,
          plan: RenderPlan.build(stack),
          outPath: '${dir.path}/out.jpg',
        ),
      );
      print('저장 ${r.width}x${r.height} ${sw.elapsedMilliseconds}ms');
    });
    dir.deleteSync(recursive: true);
  });
}
