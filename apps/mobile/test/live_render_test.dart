import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beauty_engine/testing.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/home/home_page.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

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
      expect(applyLutRgba(px, lut, 0.5), [128, 128, 128, 255]);
    });

    testWidgets('앱 LUT 파일을 읽으면 띠 크기 그대로 표가 된다', (tester) async {
      final f = builtInFilters.first;
      final lut = await tester.runAsync(() => LutCache().table(f.id));
      expect(lut!.size, 33);
      expect(lut.data.length, 33 * 33 * 33 * 3);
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
      expect(applyMatrix(r.matrix, 100, 100, 100).first, greaterThan(100));
    });

    test('실시간 렌더러가 못 그리는 조정 값은 조절판에서 빠진다', () {
      final basic = ToolRegistry.builtIn['adjust.basic']!;
      expect(liveSupportsParam(basic, 'brightness'), isTrue);
      expect(liveSupportsParam(basic, 'highlights'), isFalse);
      expect(liveSupportsTool(ToolRegistry.builtIn['skin.smooth']!), isFalse);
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

  group('화면 (엔진 없는 빌드)', () {
    test('홈 도구 칸은 실시간 렌더러가 그리는 묶음만 보인다', () {
      final live = HomePage.shownCategories(ToolRegistry.builtIn, full: false);
      expect(live, containsAll([ToolCategory.filter, ToolCategory.adjust, ToolCategory.edit]));
      expect(live, isNot(contains(ToolCategory.beauty)));
      expect(
        HomePage.shownCategories(ToolRegistry.builtIn, full: true),
        contains(ToolCategory.beauty),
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
      expect(find.text(toolLabel(en, 'skin.smooth')), findsNothing);
      const args = EditorArgs(projectId: 'p1', category: ToolCategory.adjust);
      final c = app.container.read(editorControllerProvider(args).notifier);
      final names = c.paramsOf(ToolRegistry.builtIn['adjust.basic']!).map((p) => p.name).toSet();
      expect(names, liveAdjustParams);
      expect(c.categories, isNot(contains(ToolCategory.beauty)), reason: '얼굴 도구 묶음은 엔진이 붙을 때');
      expect(c.toolsIn(ToolCategory.adjust).map((t) => t.id), ['adjust.basic']);
    });
  });
}

class _FailingEngine extends FakeRenderEngine {
  _FailingEngine(this.code);

  final EngineErrorCode code;

  @override
  Future<ExportResult> export(ExportRequest request) async => throw EngineException(code);
}

class _RecordingExporter extends DartExporter {
  int calls = 0;

  @override
  Future<ExportResult> export(ExportRequest request) async {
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
