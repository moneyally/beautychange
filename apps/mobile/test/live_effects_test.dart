import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

/// 필터 뒤 효과 단계 (반짝이·그레인·비네트·빛번짐): 필터 기본 효과가 실제로 그려지고, 미리보기·저장이 같은 식을 쓴다.
void main() {
  RenderPlan plan(List<(String, Map<String, Object?>)> ops) {
    var stack = EditStack.empty;
    for (final (i, (type, params)) in ops.indexed) {
      stack = stack.apply(
        EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 21)),
      );
    }
    return RenderPlan.build(stack);
  }

  group('효과 값', () {
    test('필터 기본 효과는 기본 강도에서 정해 둔 값 그대로, 강도를 줄이면 같이 준다', () {
      // film_disposable: 기본 강도 85, grain 30 · vignette 12
      final full = LiveRecipe.from(
        plan([
          ('filter.lut', {'filter': 'film_disposable', 'amount': 85}),
        ]),
      ).effects;
      expect(full.grain, closeTo(0.30, 1e-9));
      expect(full.vignette, closeTo(0.12, 1e-9));
      final half = LiveRecipe.from(
        plan([
          ('filter.lut', {'filter': 'film_disposable', 'amount': 51}),
        ]),
      ).effects;
      expect(half.grain, closeTo(0.18, 1e-9));
    });

    test('반짝이 필터는 모양·자리까지 필터 정의를 따른다', () {
      final e = LiveRecipe.from(
        plan([
          ('filter.lut', {'filter': 'portrait_cloud', 'amount': 70}),
        ]),
      ).effects;
      expect(e.sparkle, closeTo(0.18, 1e-9));
      expect(e.halation, closeTo(0.08, 1e-9));
      expect(e.sparkleStyle, 'star');
      expect(e.sparkleSource, 'face');
    });

    test('효과 도구를 쓰면 필터 기본 효과보다 그 값이 이긴다', () {
      final e = LiveRecipe.from(
        plan([
          ('filter.lut', {'filter': 'film_disposable', 'amount': 85}),
          ('effect.grain', {'amount': 0, 'size': 30}),
          ('effect.sparkle', {'amount': 60, 'size': 40, 'style': 'heart', 'source': 'all'}),
        ]),
      ).effects;
      expect(e.grain, 0);
      expect(e.vignette, closeTo(0.12, 1e-9));
      expect(e.sparkle, closeTo(0.6, 1e-9));
      expect(e.sparkleStyle, 'heart');
    });

    test('필터가 없으면 효과도 없다', () {
      expect(hasEffects(LiveRecipe.from(plan(const [])).effects), isFalse);
    });
  });

  group('반짝이 자리', () {
    Uint8List dark(int w, int h, List<(int, int)> bright) {
      final px = Uint8List(w * h * 4);
      for (var i = 0; i < w * h; i++) {
        px[i * 4] = 30;
        px[i * 4 + 1] = 30;
        px[i * 4 + 2] = 30;
        px[i * 4 + 3] = 255;
      }
      for (final (x, y) in bright) {
        for (var dy = -2; dy <= 2; dy++) {
          for (var dx = -2; dx <= 2; dx++) {
            final i = ((y + dy) * w + x + dx) * 4;
            px[i] = 250;
            px[i + 1] = 250;
            px[i + 2] = 250;
          }
        }
      }
      return px;
    }

    test('밝은 곳에 붙고, 같은 사진이면 늘 같은 자리다', () {
      final px = dark(120, 80, [(30, 20), (90, 60)]);
      final a = findSparkles(px, 120, 80);
      final b = findSparkles(px, 120, 80);
      expect(a, b);
      expect(a.length, 2);
      final near = a.every(
        (p) =>
            ((p.x * 120 - 30).abs() < 4 && (p.y * 80 - 20).abs() < 4) ||
            ((p.x * 120 - 90).abs() < 4 && (p.y * 80 - 60).abs() < 4),
      );
      expect(near, isTrue);
    });

    test('얼굴 둘레 반짝이는 얼굴 테두리 근처에, 얼굴이 없으면 밝은 곳으로', () {
      final px = dark(100, 100, [(10, 10)]);
      final face = FaceGeometry(
        oval: [
          for (var i = 0; i < 36; i++)
            Offset(0.5 + 0.2 * math.cos(i * math.pi / 18), 0.5 + 0.25 * math.sin(i * math.pi / 18)),
        ],
        leftEye: const [Offset(0.42, 0.45), Offset(0.45, 0.44), Offset(0.48, 0.45)],
        rightEye: const [Offset(0.52, 0.45), Offset(0.55, 0.44), Offset(0.58, 0.45)],
      );
      final ring = findSparkles(px, 100, 100, source: 'face', faces: [face]);
      expect(ring, isNotEmpty);
      for (final p in ring) {
        expect((p.x - 0.5).abs(), lessThan(0.23));
        expect((p.y - 0.5).abs(), lessThan(0.28));
      }
      final none = findSparkles(px, 100, 100, source: 'face');
      expect(none.first.x, closeTo(0.1, 0.03));
      expect(none.first.y, closeTo(0.1, 0.03));
    });
  });

  group('자리 옮기기', () {
    test('돌리기·뒤집기·자르기를 그림 그리기와 같은 식으로 옮긴다', () {
      LiveRecipe r(List<(String, Map<String, Object?>)> ops) => LiveRecipe.from(plan(ops));
      // 원본 100×50 을 90° 돌리면 결과 50×100, 원본 왼쪽 위는 결과 오른쪽 위.
      final rot = r([
        ('edit.rotate', {'angle': 90, 'flipH': false, 'flipV': false}),
      ]);
      final p = rot.baseToOut(100, 50, const Size(50, 100), 0, 0);
      expect(p.dx, closeTo(50, 1e-6));
      expect(p.dy, closeTo(0, 1e-6));
      final flip = r([
        ('edit.rotate', {'angle': 0, 'flipH': true, 'flipV': false}),
      ]);
      expect(flip.baseToOut(100, 50, const Size(100, 50), 0, 0).dx, closeTo(100, 1e-6));
      final crop = r([
        (
          'edit.crop',
          {
            'rect': {'x': 0.5, 'y': 0, 'w': 0.5, 'h': 1},
            'aspect': 'free',
          },
        ),
      ]);
      expect(crop.baseToOut(100, 50, const Size(50, 50), 0.5, 0).dx, closeTo(0, 1e-6));
    });
  });

  group('저장 그림', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('fx'));
    tearDown(() => dir.deleteSync(recursive: true));

    String photo(int w, int h, img.Color c, {List<(int, int, int)> squares = const []}) {
      final image = img.Image(width: w, height: h)..clear(c);
      for (final (x, y, s) in squares) {
        img.fillRect(
          image,
          x1: x,
          y1: y,
          x2: x + s,
          y2: y + s,
          color: img.ColorRgb8(255, 255, 255),
        );
      }
      final path = '${dir.path}/src.png';
      File(path).writeAsBytesSync(img.encodePng(image));
      return path;
    }

    Future<img.Image> save(WidgetTester tester, String src, RenderPlan p) async {
      final out = '${dir.path}/out.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(sourcePath: src, plan: p, outPath: out, format: ImageFormat.png),
        ),
      );
      return img.decodePng(File(out).readAsBytesSync())!;
    }

    testWidgets('비네트는 가장자리만 어둡게 하고 가운데는 그대로 둔다', (tester) async {
      final src = photo(64, 64, img.ColorRgb8(160, 160, 160));
      final out = await save(
        tester,
        src,
        plan([
          ('effect.vignette', {'amount': 50}),
        ]),
      );
      expect(out.getPixel(32, 32).r, closeTo(160, 2));
      expect(out.getPixel(0, 0).r, lessThan(120));
    });

    testWidgets('그레인은 평평한 회색에 결을 만든다', (tester) async {
      final src = photo(64, 64, img.ColorRgb8(128, 128, 128));
      final out = await save(
        tester,
        src,
        plan([
          ('effect.grain', {'amount': 100, 'size': 30}),
        ]),
      );
      final values = {
        for (var y = 0; y < 64; y += 3)
          for (var x = 0; x < 64; x += 3) out.getPixel(x, y).r.toInt(),
      };
      expect(values.length, greaterThan(5));
    });

    testWidgets('반짝이는 밝은 곳 둘레를 더 밝게 한다', (tester) async {
      // 반짝이 크기는 긴 변 비율 (600, size 100 → 반지름 ~15px).
      final src = photo(600, 600, img.ColorRgb8(40, 40, 40), squares: [(300, 300, 6)]);
      final before = await save(tester, src, plan(const []));
      final after = await save(
        tester,
        src,
        plan([
          ('effect.sparkle', {'amount': 100, 'size': 100, 'style': 'star', 'source': 'highlights'}),
        ]),
      );
      // 흰 점 바로 옆 (점 밖) 이 반짝이 빛으로 밝아진다.
      expect(after.getPixel(296, 303).r, greaterThan(before.getPixel(296, 303).r + 20));
      // 멀리 떨어진 곳은 그대로.
      expect(after.getPixel(30, 30).r, closeTo(before.getPixel(30, 30).r, 2));
    });

    testWidgets('빛번짐은 아주 밝은 곳 둘레에만 붉은빛을 더한다', (tester) async {
      // 번짐 폭은 긴 변 비율 (600 → 흐림 4px).
      final src = photo(600, 600, img.ColorRgb8(20, 20, 20), squares: [(250, 250, 100)]);
      final out = await save(
        tester,
        src,
        plan([
          ('effect.film', {'halation': 100, 'dust': 0}),
        ]),
      );
      final edge = out.getPixel(246, 300);
      expect(edge.r, greaterThan(edge.b + 8));
      expect(out.getPixel(30, 30).r, closeTo(20, 2));
    });
  });
}
