import 'dart:io';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 곡선(adjust.curve)·색상별 조정(adjust.hsl): 셰이더 그림 = Dart 계산(finishOf), 사진이 실제로 바뀐다.
void main() {
  RenderPlan plan(List<(String, Map<String, Object?>)> ops) {
    var stack = EditStack.empty;
    for (final (i, (type, params)) in ops.indexed) {
      stack = stack.apply(
        EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 23)),
      );
    }
    return RenderPlan.build(stack);
  }

  const sCurve = {
    'rgb': [
      [0, 0],
      [64, 40],
      [192, 220],
      [255, 255],
    ],
  };

  group('계산', () {
    test('8색 띠 가중치는 어느 색상에서나 합이 1, 띠 가운데에선 그 띠만', () {
      for (var h = 0.0; h < 360; h += 7.3) {
        var sum = 0.0;
        for (var k = 0; k < 8; k++) {
          sum += hslBandWeight(h, k);
        }
        expect(sum, closeTo(1, 1e-9), reason: 'h=$h');
      }
      for (var k = 0; k < 8; k++) {
        expect(hslBandWeight(hslCenters[k], k), closeTo(1, 1e-9));
      }
    });

    test('회색·흰색·검정은 색상별 조정을 해도 그대로', () {
      final all = List<double>.filled(24, 1);
      // 아주 살짝 색이 도는 회색까지 (흰 벽·회색 옷 — 채도를 올려도 물들면 안 됨).
      for (final c in [
        (r: 0.0, g: 0.0, b: 0.0),
        (r: 0.3, g: 0.3, b: 0.3),
        (r: 0.5, g: 0.5, b: 0.52),
        (r: 0.72, g: 0.71, b: 0.7),
        (r: 1.0, g: 1.0, b: 1.0),
      ]) {
        final out = hslOf(c, all);
        expect(out.r, closeTo(c.r, 3e-3), reason: '$c');
        expect(out.g, closeTo(c.g, 3e-3), reason: '$c');
        expect(out.b, closeTo(c.b, 3e-3), reason: '$c');
      }
    });

    test('파랑 띠 채도 −100 은 파란 하늘을 회색에 가깝게, 빨간 옷은 그대로', () {
      final hsl = List<double>.filled(24, 0)..[8 + 5] = -1;
      final sky = hslOf((r: 0.25, g: 0.45, b: 0.9), hsl);
      final sat = srgbToOkLch(sky).c;
      expect(sat, lessThan(srgbToOkLch((r: 0.25, g: 0.45, b: 0.9)).c * 0.3));
      final red = hslOf((r: 0.85, g: 0.15, b: 0.12), hsl);
      expect(red.r, closeTo(0.85, 0.02));
    });

    test('곡선 값이 없으면 곡선 단계를 안 만든다 (렌더러가 곡선 그림을 안 쓴다)', () {
      final r = LiveRecipe.from(
        plan([
          ('adjust.curve', const {'curve': 'x'}),
        ]),
      );
      expect(r.finish.active, isFalse);
      expect(r.hasTone, isFalse);
      final s = LiveRecipe.from(
        plan([
          ('adjust.curve', const {'curve': sCurve}),
        ]),
      );
      expect(s.finish.curve, isNotNull);
      expect(s.hasTone, isTrue);
    });

    test('곡선·색상별 조정은 실시간 렌더러가 그리는 도구다', () {
      expect(liveTools, containsAll(['adjust.curve', 'adjust.hsl']));
    });
  });

  group('셰이더 = 계산', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('finish'));
    tearDown(() => dir.deleteSync(recursive: true));

    String photo(img.Color c) {
      final path = '${dir.path}/src.png';
      File(path).writeAsBytesSync(img.encodePng(img.Image(width: 8, height: 8)..clear(c)));
      return path;
    }

    for (final (name, ops, rgb) in [
      (
        'S 곡선 (어두운 회색)',
        [
          ('adjust.curve', {'curve': sCurve}),
        ],
        (60, 60, 60),
      ),
      (
        'S 곡선 (밝은 색)',
        [
          ('adjust.curve', {'curve': sCurve}),
        ],
        (210, 180, 150),
      ),
      (
        '빨강 채널만 올린 곡선',
        [
          (
            'adjust.curve',
            {
              'curve': {
                'r': [
                  [0, 40],
                  [255, 255],
                ],
              },
            },
          ),
        ],
        (100, 120, 140),
      ),
      (
        '주황 채도 +60 (피부색)',
        [
          (
            'adjust.hsl',
            {
              'hsl': {
                'orange': [0, 60, 0],
              },
            },
          ),
        ],
        (220, 170, 140),
      ),
      (
        '파랑 색상 +50 · 밝기 −40',
        [
          (
            'adjust.hsl',
            {
              'hsl': {
                'blue': [50, 0, -40],
              },
            },
          ),
        ],
        (60, 110, 220),
      ),
      (
        '곡선 + 색상별 + 하이라이트',
        [
          ('adjust.basic', {'highlights': 30}),
          ('adjust.curve', {'curve': sCurve}),
          (
            'adjust.hsl',
            {
              'hsl': {
                'green': [-30, 40, 10],
              },
            },
          ),
        ],
        (90, 170, 80),
      ),
    ]) {
      testWidgets('$name: 저장한 그림이 계산과 같고 실제로 바뀐다', (tester) async {
        final src = photo(img.ColorRgb8(rgb.$1, rgb.$2, rgb.$3));
        final out = '${dir.path}/out.png';
        final p = plan(ops);
        await tester.runAsync(
          () => DartExporter().export(
            ExportRequest(sourcePath: src, plan: p, outPath: out, format: ImageFormat.png),
          ),
        );
        final px = img.decodePng(File(out).readAsBytesSync())!.getPixel(4, 4);
        final r = LiveRecipe.from(p);
        final c = (r: rgb.$1 / 255, g: rgb.$2 / 255, b: rgb.$3 / 255);
        final toned = toneOf(c.r, c.g, c.b, c, r.tone);
        final want = finishOf(toned, r.finish);
        expect(
          (px.r - want.r * 255).abs(),
          lessThanOrEqualTo(2),
          reason: '$name r ${want.r * 255}',
        );
        expect(
          (px.g - want.g * 255).abs(),
          lessThanOrEqualTo(2),
          reason: '$name g ${want.g * 255}',
        );
        expect(
          (px.b - want.b * 255).abs(),
          lessThanOrEqualTo(2),
          reason: '$name b ${want.b * 255}',
        );
        final moved = (px.r - rgb.$1).abs() + (px.g - rgb.$2).abs() + (px.b - rgb.$3).abs();
        expect(moved, greaterThan(6), reason: '$name 이 실제로 바뀌어야 한다');
      });
    }
  });
}
