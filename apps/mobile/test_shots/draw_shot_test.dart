// 그리기 펜 네 가지를 실제 저장 코드로 사진 위에. PHOTO=사진, OUT=결과 png.
import 'dart:io';
import 'dart:math' as math;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('펜', (tester) async {
    List<Offset> wave(double y, double amp) => [
      for (var i = 0; i <= 60; i++)
        Offset(0.08 + 0.84 * i / 60, y + amp * math.sin(i / 60 * math.pi * 6)),
    ];
    List<Offset> heart(double cx, double cy, double s) => [
      for (var i = 0; i <= 50; i++)
        () {
          final t = i / 50 * 2 * math.pi;
          final x = 16 * math.pow(math.sin(t), 3) / 17;
          final y =
              -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)) /
              17;
          return Offset(cx + x * s, cy + y * s * 0.67);
        }(),
    ];
    final strokes = [
      for (final (i, pen) in [
        DrawPen.pen,
        DrawPen.marker,
        DrawPen.crayon,
        DrawPen.neon,
      ].indexed) ...[
        DrawStroke(
          pen: pen,
          color: const [
            Color(0xFFFFFFFF),
            Color(0xFFFFD84D),
            Color(0xFFFF4D79),
            Color(0xFF8FD3FF),
          ][i],
          r: 0.005,
          points: wave(0.62 + 0.09 * i, 0.012),
        ),
        DrawStroke(
          pen: pen,
          color: const [
            Color(0xFFFFFFFF),
            Color(0xFFFFD84D),
            Color(0xFFFF4D79),
            Color(0xFF8FD3FF),
          ][i],
          r: 0.005,
          points: heart(0.16 + 0.22 * i, 0.12, 0.08),
        ),
      ],
    ];
    final plan = RenderPlan.build(
      EditStack.empty.apply(
        EditOp(
          id: 'd',
          type: drawTool,
          params: {
            'strokes': [for (final s in strokes) s.toJson()],
          },
          createdAt: DateTime(2026),
        ),
      ),
    );
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(
          sourcePath: Platform.environment['PHOTO'] ?? 'assets/ai_covers/snow_day.webp',
          plan: plan,
          outPath: Platform.environment['OUT'] ?? 'out/draw.png',
          format: ImageFormat.png,
        ),
      ),
    );
  });
}
