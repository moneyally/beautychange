import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/lut_files.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// ADR 0016 실시간 렌더러: 네이티브 엔진 없이 색·필터·돌리기를 바로 그리고 저장한다.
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

  group('LUT 보간', () {
    test('같은 색을 돌려주는 LUT 는 색을 바꾸지 않는다', () {
      final lut = LutTable.identity(33);
      final out = Float32List(3);
      for (final c in [(0.0, 0.0, 0.0), (1.0, 1.0, 1.0), (0.2, 0.7, 0.45), (0.91, 0.13, 0.5)]) {
        lut.sampleInto(c.$1, c.$2, c.$3, out);
        expect(out[0], closeTo(c.$1, 1e-6));
        expect(out[1], closeTo(c.$2, 1e-6));
        expect(out[2], closeTo(c.$3, 1e-6));
      }
    });

    test('사면체 보간이 굽는 도구(tool Lut3D.sample)와 같은 값을 낸다', () {
      // tool 쪽 Lut3D.generate(5, …).sample 로 뽑은 기준값 (2026-12-21). 식이 갈라지면 여기서 걸린다.
      final lut = _generate(5, (r, g, b) => (r * r, math.sqrt(g), (r + b) / 2));
      const gold = [
        ((0.1, 0.2, 0.3), (0.025, 0.4, 0.2)),
        ((0.9, 0.5, 0.1), (0.825, 0.7071067811865476, 0.5)),
        ((0.33, 0.33, 0.77), (0.1225, 0.5662741699796952, 0.55)),
        ((0.6, 0.8, 0.4), (0.375, 0.8928203230275509, 0.5)),
        ((0.05, 0.95, 0.5), (0.0125, 0.9732050807568877, 0.275)),
        ((0.7, 0.2, 0.9), (0.5, 0.4, 0.8)),
        ((0.5, 0.5, 0.5), (0.25, 0.7071067811865476, 0.5)),
        ((1.0, 0.0, 0.25), (1.0, 0.0, 0.625)),
      ];
      final out = Float32List(3);
      for (final (input, want) in gold) {
        lut.sampleInto(input.$1, input.$2, input.$3, out);
        expect(out[0], closeTo(want.$1, 1e-5), reason: '$input r');
        expect(out[1], closeTo(want.$2, 1e-5), reason: '$input g');
        expect(out[2], closeTo(want.$3, 1e-5), reason: '$input b');
      }
    });

    test('강도만큼 원본과 섞는다 (0 = 원본, 1 = 필터 끝까지)', () {
      final lut = _generate(9, (r, g, b) => (1 - r, 1 - g, 1 - b));
      final px = Uint8List.fromList([40, 120, 200, 255]);
      expect(applyLutRgba(px, lut, 0), [40, 120, 200, 255]);
      expect(applyLutRgba(px, lut, 1), [215, 135, 55, 255]);
      // 0.5 는 127.5 — 흩뿌려 내림이라 127 이나 128 (픽셀마다 정해진 값).
      for (final v in applyLutRgba(px, lut, 0.5).take(3)) {
        expect(v, inInclusiveRange(127, 128));
      }
    });

    testWidgets('앱 LUT 파일을 읽으면 띠 크기 그대로 표가 된다', (tester) async {
      final f = builtInFilters.first;
      final lut = await tester.runAsync(() => LutCache().table(f.id));
      expect(lut!.size, 33);
      expect(lut.data.length, 33 * 33 * 33 * 3);
    });
  });

  group('8비트로 내리기', () {
    test('흩뿌려 내림: 넓은 칸의 평균이 실제 값(소수)에 맞는다 — 반올림처럼 한쪽으로 쏠리지 않는다', () {
      // 100 을 101 로 보내는 표, 강도 0.5 → 실제 값 100.5. 반올림이면 전부 101(평균 오차 0.5).
      final lut = _generate(33, (r, g, b) => (r + 1 / 255, g + 1 / 255, b + 1 / 255));
      const n = 4096;
      final px = Uint8List(n * 4);
      for (var i = 0; i < n; i++) {
        px[i * 4] = 100;
        px[i * 4 + 1] = 100;
        px[i * 4 + 2] = 100;
        px[i * 4 + 3] = 255;
      }
      final out = applyLutRgba(px, lut, 0.5);
      var sum = 0;
      for (var i = 0; i < n; i++) {
        sum += out[i * 4];
        expect(out[i * 4], out[i * 4 + 2], reason: '세 채널이 같은 값을 써서 회색이 색 잡음을 안 얻는다');
      }
      expect(sum / n, closeTo(100.5, 0.05));
    });
  });

  group('피부 보호', () {
    test('굽는 도구(tool protectSkin)와 같은 값을 낸다', () {
      // packages/edit_core/lib/src/lut/recipe.dart protectSkin 으로 뽑은 기준값 (2026-12-21, ADR 0021 변화 상한 식).
      const gold = [
        (
          (0.85, 0.62, 0.5),
          (0.7, 0.75, 0.8),
          0.9,
          (0.9046965740875289, 0.6802173477771168, 0.6444979443402731),
        ),
        (
          (0.55, 0.38, 0.3),
          (0.4, 0.4, 0.6),
          0.6,
          (0.5582893003899025, 0.3527231548121887, 0.43401678479306666),
        ),
        (
          (0.95, 0.8, 0.7),
          (1.0, 0.7, 0.9),
          1.0,
          (0.9409483766864433, 0.7689958111120571, 0.6698930222483708),
        ),
        (
          (0.3, 0.2, 0.15),
          (0.35, 0.3, 0.1),
          0.75,
          (0.3846739667915416, 0.27695105347996873, 0.18087908361760405),
        ),
        ((0.2, 0.5, 0.9), (0.1, 0.6, 0.7), 0.9, (0.1, 0.6, 0.7)),
        // 연한 색 (벽·흰 옷): 색상 경계가 넓고 완만하다 (2026-12-26).
        (
          (0.74, 0.72, 0.675),
          (0.66, 0.72, 0.74),
          0.9,
          (0.7143782830184593, 0.710990470941431, 0.6597584173836372),
        ),
        (
          (0.85, 0.82, 0.83),
          (0.8, 0.85, 0.8),
          0.9,
          (0.8216327925756587, 0.8437268414355924, 0.786950738789411),
        ),
      ];
      for (final (i, o, a, want) in gold) {
        final got = protectSkin((r: i.$1, g: i.$2, b: i.$3), (r: o.$1, g: o.$2, b: o.$3), a);
        expect(got.r, closeTo(want.$1, 1e-9), reason: '$i r');
        expect(got.g, closeTo(want.$2, 1e-9), reason: '$i g');
        expect(got.b, closeTo(want.$3, 1e-9), reason: '$i b');
      }
    });

    test('표에 구운 피부 보호는 표 칸마다 protectSkin 과 같고, 0 이면 표를 그대로 둔다', () {
      final lut = _generate(9, (r, g, b) => (b, g, r));
      expect(identical(lut.withSkinProtect(0), lut), isTrue);
      final p = lut.withSkinProtect(0.9);
      const n = 8;
      for (final (r, g, b) in [(7, 5, 4), (6, 4, 3), (2, 4, 7), (8, 7, 6)]) {
        final i = ((b * 9 + g) * 9 + r) * 3;
        final want = protectSkin(
          (r: r / n, g: g / n, b: b / n),
          (r: lut.data[i], g: lut.data[i + 1], b: lut.data[i + 2]),
          0.9,
        );
        expect(p.data[i], closeTo(want.r, 1e-6));
        expect(p.data[i + 1], closeTo(want.g, 1e-6));
        expect(p.data[i + 2], closeTo(want.b, 1e-6));
      }
    });

    testWidgets('피부 보호가 있는 필터는 표에 피부 보호가 구워져 있다', (tester) async {
      final f = builtInFilters.firstWhere((d) => d.skinProtect > 0);
      final cached = await tester.runAsync(() => LutCache().table(f.id));
      final raw = await tester.runAsync(() async {
        return decodeLutPng(await loadLutBytes(f.lutAsset(CameraLens.rear)));
      });
      final want = raw!.withSkinProtect(f.skinProtect / 100);
      expect(cached!.data, want.data);
      expect(cached.data, isNot(raw.data), reason: '피부 보호가 실제로 무언가를 바꿔야 한다');
    });

    testWidgets('모든 기본 필터 LUT 를 읽고 피부 보호까지 구울 수 있다', (tester) async {
      final cache = LutCache();
      for (final f in builtInFilters) {
        final t = await tester.runAsync(() => cache.table(f.id));
        expect(t!.size, 33, reason: f.id);
      }
    });
  });

  group('색 행렬', () {
    test('값이 모두 0 이면 아무것도 바꾸지 않는다', () {
      expect(applyMatrix(adjustMatrix(const {}), 12, 128, 240), [12, 128, 240]);
    });

    test('밝기를 올리면 밝아지고, 노출 +50 은 두 배', () {
      final up = applyMatrix(adjustMatrix(const {'brightness': 50}), 100, 100, 100);
      expect(up.every((v) => v > 100), isTrue);
      expect(applyMatrix(adjustMatrix(const {'exposure': 50}), 60, 30, 10), [120, 60, 20]);
    });

    test('채도 -50 은 회색, 대비 +는 어두운 곳을 더 어둡게', () {
      final gray = applyMatrix(adjustMatrix(const {'saturation': -50}), 200, 50, 90);
      expect(gray[0], gray[1]);
      expect(gray[1], gray[2]);
      final dark = applyMatrix(adjustMatrix(const {'contrast': 50}), 60, 60, 60);
      expect(dark[0], lessThan(60));
    });

    test('색온도 +는 빨강을 올리고 파랑을 내린다, 흐리게는 검정을 들어 올린다', () {
      final warm = applyMatrix(adjustMatrix(const {'temperature': 50}), 100, 100, 100);
      expect(warm[0], greaterThan(100));
      expect(warm[2], lessThan(100));
      expect(applyMatrix(adjustMatrix(const {'fade': 100}), 0, 0, 0).first, greaterThan(0));
    });

    test('행렬 합치기는 차례대로 적용한 것과 같다', () {
      final a = adjustMatrix(const {'exposure': 20});
      final b = adjustMatrix(const {'brightness': -10});
      final once = applyMatrix(composeMatrix(a, b), 80, 140, 30);
      final twice = applyMatrix(
        b,
        applyMatrix(a, 80, 140, 30)[0],
        applyMatrix(a, 80, 140, 30)[1],
        applyMatrix(a, 80, 140, 30)[2],
      );
      for (var i = 0; i < 3; i++) {
        expect((once[i] - twice[i]).abs(), lessThanOrEqualTo(1));
      }
    });
  });

  group('계획 → 레시피', () {
    test('필터·강도·조정·돌리기를 계획에서 그대로 읽는다', () {
      final f = builtInFilters.first;
      final r = LiveRecipe.from(
        plan([
          ('adjust.basic', {'brightness': 20}),
          ('filter.lut', {'filter': f.id, 'amount': 60}),
          ('edit.rotate', {'angle': 90, 'flipH': true, 'flipV': false}),
        ]),
      );
      expect(r.filterId, f.id);
      expect(r.filterAmount, closeTo(0.6, 1e-9));
      expect(r.angle, 90);
      expect(r.swapsSides, isTrue);
      expect(r.flipH, isTrue);
      final t = LiveRecipe.from(
        plan([
          ('adjust.basic', {'highlights': 50, 'shadows': -25, 'vibrance': 10, 'clarity': -50}),
        ]),
      ).tone;
      expect((t.highlights, t.shadows, t.vibrance, t.clarity), (1.0, -0.5, 0.2, -1.0));
      expect(applyMatrix(r.matrix, 100, 100, 100).first, greaterThan(100));
    });

    test('조정 값은 전부 그리고, 피부 보정은 색으로 그리고, 얼굴형은 얼굴 윤곽으로 휜다', () {
      final basic = ToolRegistry.builtIn['adjust.basic']!;
      expect(liveSupportsParam(basic, 'brightness'), isTrue);
      expect(liveSupportsParam(basic, 'highlights'), isTrue, reason: '톤 셰이더로 그린다');
      expect(
        basic.params.every((p) => liveSupportsParam(basic, p.name)),
        isTrue,
        reason: '조정 값 전부 열림',
      );
      for (final id in ['skin.smooth', 'skin.tone', 'skin.shine']) {
        expect(liveSupportsTool(ToolRegistry.builtIn[id]!), isTrue, reason: id);
      }
      for (final id in reshapeTools) {
        expect(
          liveSupportsTool(ToolRegistry.builtIn[id]!),
          isTrue,
          reason: '$id — 얼굴을 찾은 사진에서 휜다 (ADR 0018)',
        );
      }
      expect(
        liveSupportsTool(ToolRegistry.builtIn['body.waist']!),
        isFalse,
        reason: '몸매는 아직 (몸 점이 없다)',
      );
      expect(
        liveSupportsTool(ToolRegistry.builtIn['skin.darkcircle']!),
        isTrue,
        reason: '눈 밑 그늘은 얼굴 점 위에 그린다 (ADR 0035 보탬 1) — 얼굴을 못 찾으면 편집기가 숨긴다',
      );
    });
  });

  group('저장 (Flutter)', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('live_export'));
    tearDown(() => dir.deleteSync(recursive: true));

    String photo(int w, int h, img.Color c) {
      final image = img.Image(width: w, height: h)..clear(c);
      final path = '${dir.path}/src.png';
      File(path).writeAsBytesSync(img.encodePng(image));
      return path;
    }

    testWidgets('돌리기 90° 면 가로세로가 바뀌고, 계획 해시를 그대로 돌려준다', (tester) async {
      final src = photo(40, 20, img.ColorRgb8(200, 100, 50));
      final p = plan([
        ('edit.rotate', {'angle': 90, 'flipH': false, 'flipV': false}),
      ]);
      final out = '${dir.path}/out.jpg';
      final result = await tester.runAsync(
        () => DartExporter().export(ExportRequest(sourcePath: src, plan: p, outPath: out)),
      );
      expect(result!.width, 20);
      expect(result.height, 40);
      expect(result.renderHash, p.hash);
      final saved = img.decodeJpg(File(out).readAsBytesSync())!;
      expect((saved.width, saved.height), (20, 40));
    });

    testWidgets('채도 -50 으로 저장하면 결과가 회색이다 (미리보기와 같은 레시피)', (tester) async {
      final src = photo(16, 16, img.ColorRgb8(220, 40, 40));
      final out = '${dir.path}/gray.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: plan([
              ('adjust.basic', {'saturation': -50}),
            ]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      final px = img.decodePng(File(out).readAsBytesSync())!.getPixel(8, 8);
      expect((px.r - px.g).abs(), lessThanOrEqualTo(2));
      expect((px.g - px.b).abs(), lessThanOrEqualTo(2));
    });

    testWidgets('밝기 +50 은 화면 색 행렬로도 실제로 밝게 저장된다 (더하는 값 단위 확인)', (tester) async {
      final src = photo(8, 8, img.ColorRgb8(100, 100, 100));
      final out = '${dir.path}/bright.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: plan([
              ('adjust.basic', {'brightness': 50}),
            ]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      final px = img.decodePng(File(out).readAsBytesSync())!.getPixel(4, 4);
      final want = applyMatrix(adjustMatrix(const {'brightness': 50}), 100, 100, 100).first;
      expect((px.r - want).abs(), lessThanOrEqualTo(2), reason: '계산($want) 과 실제 그림이 같아야 한다');
    });

    testWidgets('사진에 적힌 방향(EXIF)대로 돌려서 푼다', (tester) async {
      final im = img.Image(width: 40, height: 20)..clear(img.ColorRgb8(255, 0, 0));
      im.exif.imageIfd.orientation = 6;
      final path = '${dir.path}/o6.jpg';
      File(path).writeAsBytesSync(img.encodeJpg(im));
      final ui = await tester.runAsync(() => decodePhoto(path, maxLongEdge: 0));
      expect((ui!.width, ui.height), (20, 40));
    });

    for (final (name, params, rgb) in [
      ('하이라이트', {'highlights': 50}, (150, 150, 150)),
      ('그림자', {'shadows': 50}, (40, 40, 40)),
      ('생동감', {'vibrance': 50}, (150, 120, 110)),
      ('안개 걷기', {'dehaze': 50}, (200, 200, 200)),
      ('뿌옇게', {'dehaze': -50}, (60, 60, 60)),
      ('살색에 건 안개 걷기', {'dehaze': 50}, (225, 190, 190)),
      ('노란 안개에 건 안개 걷기', {'dehaze': 50}, (190, 200, 150)),
    ]) {
      testWidgets('$name 값은 셰이더 그림과 계산(toneOf)이 같다', (tester) async {
        final src = photo(8, 8, img.ColorRgb8(rgb.$1, rgb.$2, rgb.$3));
        final out = '${dir.path}/tone.png';
        await tester.runAsync(
          () => DartExporter().export(
            ExportRequest(
              sourcePath: src,
              plan: plan([('adjust.basic', params)]),
              outPath: out,
              format: ImageFormat.png,
            ),
          ),
        );
        final px = img.decodePng(File(out).readAsBytesSync())!.getPixel(4, 4);
        final c = (r: rgb.$1 / 255, g: rgb.$2 / 255, b: rgb.$3 / 255);
        final r = LiveRecipe.from(plan([('adjust.basic', params)]));
        final want = toneOf(c.r, c.g, c.b, c, r.tone);
        expect((px.r - want.r * 255).abs(), lessThanOrEqualTo(2), reason: '$name r');
        expect((px.g - want.g * 255).abs(), lessThanOrEqualTo(2), reason: '$name g');
        expect((px.b - want.b * 255).abs(), lessThanOrEqualTo(2), reason: '$name b');
        expect((px.r, px.g, px.b) != rgb, isTrue, reason: '$name 이 실제로 바뀌어야 한다');
      });
    }

    testWidgets('선명도는 경계의 대비를 키우고 평평한 곳은 그대로 둔다', (tester) async {
      // 흐림 세기는 긴 변에 비례(1/200) — 실제 사진 크기에 가깝게 800 으로.
      final im = img.Image(width: 800, height: 16);
      for (final p in im) {
        final v = p.x < 400 ? 90 : 160;
        p
          ..r = v
          ..g = v
          ..b = v;
      }
      final src = '${dir.path}/edge.png';
      File(src).writeAsBytesSync(img.encodePng(im));
      final out = '${dir.path}/clar.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: plan([
              ('adjust.basic', {'clarity': 50}),
            ]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      final o = img.decodePng(File(out).readAsBytesSync())!;
      expect(o.getPixel(398, 8).r, lessThan(90), reason: '경계 바로 앞 어두운 쪽은 더 어둡게');
      expect(o.getPixel(402, 8).r, greaterThan(160), reason: '경계 바로 뒤 밝은 쪽은 더 밝게');
      expect((o.getPixel(100, 8).r - 90).abs(), lessThanOrEqualTo(3), reason: '멀리 평평한 곳은 그대로');
    });

    Future<img.Image> sharpened(
      WidgetTester tester,
      img.Image im,
      Map<String, Object?> params,
    ) async {
      final src = '${dir.path}/sh_src.png';
      File(src).writeAsBytesSync(img.encodePng(im));
      final out = '${dir.path}/sh.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: plan([('adjust.basic', params)]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      return img.decodePng(File(out).readAsBytesSync())!;
    }

    img.Image stripes(int Function(int x, int y) v) {
      final im = img.Image(width: 600, height: 16);
      for (final p in im) {
        final c = v(p.x, p.y);
        p
          ..r = c
          ..g = c
          ..b = c;
      }
      return im;
    }

    testWidgets('또렷하게는 경계 바로 옆만 키우고, 셰이더와 계산(toneOf)이 같다', (tester) async {
      final o = await sharpened(tester, stripes((x, _) => x < 300 ? 100 : 200), {'sharpen': 100});
      final r = LiveRecipe.from(
        plan([
          ('adjust.basic', {'sharpen': 100}),
        ]),
      );
      Rgb g(int v) => (r: v / 255, g: v / 255, b: v / 255);
      // 299 칸: 이웃 = 왼쪽 100 · 오른쪽 200 · 위아래 100 (거리 1칸 — 긴 변 600 < 1500).
      final want = toneOf(
        100 / 255,
        100 / 255,
        100 / 255,
        g(100),
        r.tone,
        detail: sharpenDetail(g(100), [g(100), g(200), g(100), g(100)]),
      );
      expect((o.getPixel(299, 8).r - want.r * 255).abs(), lessThanOrEqualTo(2), reason: '어두운 쪽 경계');
      // 차이 25/255 → 문턱을 빼고 상한 0.08 × 1.5 만큼만 (상한이 없으면 64 근처까지 간다).
      expect(o.getPixel(299, 8).r, inInclusiveRange(67, 72), reason: '상한까지만 어둡게');
      expect(o.getPixel(300, 8).r, greaterThan(220), reason: '밝은 쪽 경계는 더 밝게');
      expect((o.getPixel(100, 8).r - 100).abs(), lessThanOrEqualTo(1), reason: '평평한 곳은 그대로');
    });

    testWidgets('또렷하게는 아주 작은 차이(노이즈)는 키우지 않는다', (tester) async {
      // 한 칸 차이(1/255)는 문턱 아래 — 바둑판 잔무늬가 거칠어지지 않아야 한다.
      final o = await sharpened(tester, stripes((x, y) => 120 + ((x + y) & 1)), {'sharpen': 100});
      for (final x in [100, 101, 300, 301]) {
        final v = 120 + ((x + 8) & 1);
        expect((o.getPixel(x, 8).r - v).abs(), lessThanOrEqualTo(1), reason: '$x');
      }
    });

    testWidgets('안개 걷기는 밝고 뿌연 곳을 주로 맑게 하고 어두운 곳은 조금만 바꾼다', (tester) async {
      final o = await sharpened(tester, stripes((x, _) => x < 300 ? 60 : 160), {'dehaze': 50});
      final dark = (o.getPixel(100, 8).r - 60).abs();
      final bright = (o.getPixel(500, 8).r - 160).abs();
      expect(dark, lessThanOrEqualTo(12), reason: '어두운 곳은 조금만');
      expect(bright, greaterThanOrEqualTo(dark * 3), reason: '밝고 뿌연 곳이 훨씬 많이 ($bright vs $dark)');
      expect(o.getPixel(500, 8).r, lessThan(156), reason: '공기 빛을 걷어 낸 만큼 진해진다');
    });

    testWidgets('안개 걷기는 뿌연 곳이 얼마나 뿌연지를 주변(흐린 그림)으로 잰다', (tester) async {
      // 밝은 안개 속 가는 어두운 줄: 줄 자체는 어둡지만 주변이 뿌여니 줄이 더 진해져야 한다.
      final o = await sharpened(tester, stripes((x, _) => x == 300 ? 60 : 170), {'dehaze': 50});
      expect(o.getPixel(300, 8).r, lessThan(45), reason: '안개 속 어두운 줄은 더 진하게');
    });

    testWidgets('안개 걷기는 분홍빛 살색을 회색보다 훨씬 덜 바꾼다 (얼굴이 빨개지지 않게)', (tester) async {
      Future<int> change(int r, int g, int b) async {
        final im = img.Image(width: 600, height: 16);
        for (final p in im) {
          p
            ..r = r
            ..g = g
            ..b = b;
        }
        final o = await sharpened(tester, im, {'dehaze': 50});
        final px = o.getPixel(300, 8);
        return (px.r - r).abs().toInt() + (px.g - g).abs().toInt() + (px.b - b).abs().toInt();
      }

      final skin = await change(225, 190, 190);
      final gray = await change(200, 200, 200);
      expect(skin * 3, lessThan(gray), reason: '살색 $skin vs 회색 $gray');
    });

    testWidgets('흑백 필터를 끝까지 씌워 저장하면 결과가 회색이다', (tester) async {
      final bw = builtInFilters.firstWhere((f) => f.id.startsWith('bw_'));
      final src = photo(16, 16, img.ColorRgb8(30, 160, 220));
      final out = '${dir.path}/bw.png';
      await tester.runAsync(
        () => DartExporter().export(
          ExportRequest(
            sourcePath: src,
            plan: plan([
              ('filter.lut', {'filter': bw.id, 'amount': 100}),
            ]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      final px = img.decodePng(File(out).readAsBytesSync())!.getPixel(8, 8);
      expect((px.r - px.b).abs(), lessThanOrEqualTo(3), reason: '파랑 쪽 원본이 회색이 됐어야 한다');
    });

    test('네이티브 저장이 안 되는 기기에서만 Flutter 저장기로 넘어간다', () async {
      final dart = _RecordingExporter();
      final fallback = LiveFallbackRenderEngine(FakeRenderEngine(unsupported: true), dart);
      final req = ExportRequest(sourcePath: 'a', plan: plan([]), outPath: 'b');
      await fallback.export(req);
      expect(dart.calls, 1);
      final broken = LiveFallbackRenderEngine(_FailingEngine(EngineErrorCode.gpuLost), dart);
      await expectLater(broken.export(req), throwsA(isA<EngineException>()));
      expect(dart.calls, 1, reason: '엔진이 있는데 실패한 건 그대로 실패 (몰래 다른 결과로 바꾸지 않는다)');
      final native = LiveFallbackRenderEngine(FakeRenderEngine(), dart);
      await native.export(req);
      expect(dart.calls, 1, reason: '네이티브가 되면 그쪽 결과');
    });
  });

  group('실시간 그림판', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('live_photo'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<void> show(WidgetTester tester, String path, RenderPlan p) async {
      // 파일 읽기·풀기는 진짜 시간에 끝난다 → runAsync 안에서 띄우고 기다린다.
      await tester.runAsync(() async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 300,
              height: 300,
              child: LivePhoto(sourcePath: path, plan: p, luts: LutCache()),
            ),
          ),
        );
        for (var i = 0; i < 10; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
          await tester.pump();
        }
      });
      await tester.pump();
    }

    String photo() {
      final path = '${dir.path}/p.png';
      File(path).writeAsBytesSync(
        img.encodePng(img.Image(width: 30, height: 20)..clear(img.ColorRgb8(90, 140, 200))),
      );
      return path;
    }

    String painterOf(WidgetTester tester) => tester
        .widget<CustomPaint>(find.byKey(const ValueKey('editor.live')))
        .painter
        .runtimeType
        .toString();

    testWidgets('톤 값이 없으면 바로 그리기, 하이라이트를 올리면 톤 셰이더로 그린다', (tester) async {
      final path = photo();
      await show(
        tester,
        path,
        plan([
          ('adjust.basic', {'brightness': 10}),
        ]),
      );
      expect(painterOf(tester), '_RecipePainter');
      await show(
        tester,
        path,
        plan([
          ('adjust.basic', {'highlights': 30}),
        ]),
      );
      expect(painterOf(tester), '_TonePainter');
    });

    testWidgets('90° 돌리면 그림 칸의 가로세로가 바뀐다', (tester) async {
      final path = photo();
      await show(
        tester,
        path,
        plan([
          ('edit.rotate', {'angle': 90, 'flipH': false, 'flipV': false}),
        ]),
      );
      final box = tester.getSize(find.byKey(const ValueKey('editor.live')));
      expect(box.height, greaterThan(box.width));
    });
  });

  group('화면 (엔진 없는 빌드)', () {
    test('실시간 렌더러가 그리는 도구가 있는 묶음: 필터·조정·편집·뷰티·얼굴형·꾸미기', () {
      final live = [
        for (final c in ToolCategory.values)
          if (ToolRegistry.builtIn
              .byCategory(c)
              .any((t) => editorSupports(t) && liveSupportsTool(t)))
            c,
      ];
      expect(
        live,
        containsAll([
          ToolCategory.filter,
          ToolCategory.adjust,
          ToolCategory.edit,
          ToolCategory.beauty,
          ToolCategory.reshape,
          ToolCategory.decor,
        ]),
      );
    });

    testWidgets('편집기는 원본 대신 실시간 그림판을 띄우고, 못 그리는 도구는 숨긴다', (tester) async {
      final t = DateTime(2026, 12, 21);
      final app = TestApp(
        fullEngine: false,
        projects: [
          Project(
            id: 'p1',
            sourcePath: '/fake/p1.jpg',
            stack: EditStack.empty,
            createdAt: t,
            updatedAt: t,
          ),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.adjust),
      );
      expect(find.byType(LivePhoto), findsOneWidget);
      expect(
        find.text(en.errorEngineUnavailable),
        findsNothing,
        reason: '실시간으로 그리니 엔진 없음 안내를 안 띄운다',
      );
      expect(find.text(toolLabel(en, 'face.shape.slim')), findsNothing);
      const args = EditorArgs(projectId: 'p1', category: ToolCategory.adjust);
      final c = app.container.read(editorControllerProvider(args).notifier);
      final names = c.paramsOf(ToolRegistry.builtIn['adjust.basic']!).map((p) => p.name).toSet();
      expect(names, liveAdjustParams);
      expect(c.categories, contains(ToolCategory.beauty));
      expect(c.toolsIn(ToolCategory.reshape).map((t) => t.id), [
        'body.liquify',
        'body.legs',
      ], reason: '얼굴을 못 찾은 사진엔 손으로 밀기·다리 길이만');
      expect(c.toolsIn(ToolCategory.adjust).map((t) => t.id), [
        'adjust.basic',
        'adjust.curve',
        'adjust.hsl',
        'effect.grain',
        'effect.vignette',
      ]);
    });
  });
}

class _FailingEngine extends FakeRenderEngine {
  new(this.code);

  final EngineErrorCode code;

  @override
  Future<ExportResult> export(ExportRequest request) async => throw EngineException(code);
}

class _RecordingExporter extends DartExporter {
  int calls = 0;

  @override
  Future<ExportResult> export(
    ExportRequest request, {
    CameraLens lens = CameraLens.rear,
    void Function(Canvas canvas, Size size)? overlay,
    List<FaceGeometry>? known,
  }) async {
    calls++;
    return ExportResult(path: request.outPath, width: 1, height: 1, renderHash: request.plan.hash);
  }
}

LutTable _generate(int size, (double, double, double) Function(double r, double g, double b) f) {
  final data = Float32List(size * size * size * 3);
  final n = size - 1;
  for (var b = 0; b < size; b++) {
    for (var g = 0; g < size; g++) {
      for (var r = 0; r < size; r++) {
        final o = f(r / n, g / n, b / n);
        final i = ((b * size + g) * size + r) * 3;
        data[i] = o.$1.clamp(0.0, 1.0);
        data[i + 1] = o.$2.clamp(0.0, 1.0);
        data[i + 2] = o.$3.clamp(0.0, 1.0);
      }
    }
  }
  return LutTable(size, data);
}
