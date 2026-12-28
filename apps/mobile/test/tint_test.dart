import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/hair_matte.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'support/test_app.dart';

/// 머리 염색·목 톤 (ADR 0056).
const (int, int) _size = (120, 160);

/// 위 1/3 머리카락(검정), 가운데 얼굴(밝은 살), 아래 왼쪽 목(어두운 살), 아래 오른쪽 흰 옷.
const (int, int, int) _hair = (38, 30, 28);
const (int, int, int) _face = (236, 200, 182);
const (int, int, int) _neck = (196, 150, 124);
const (int, int, int) _cloth = (240, 240, 238);

(int, int, int) _colorAt(int x, int y) => y < 50
    ? _hair
    : y < 110
    ? _face
    : x < 60
    ? _neck
    : _cloth;

Uint8List _photo() {
  final (w, h) = _size;
  final px = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final (r, g, b) = _colorAt(x, y);
      px.setAll((y * w + x) * 4, [r, g, b, 255]);
    }
  }
  return px;
}

Uint8List _map(bool Function(int x, int y) on) {
  final (w, h) = _size;
  return Uint8List.fromList([
    for (var y = 0; y < h; y++)
      for (var x = 0; x < w; x++) (on(x, y) ? 1 : 0) * 255,
  ]);
}

FaceParts _parts({bool hair = true, (int, int, int)? neck}) {
  final px = _photo();
  final (w, h) = _size;
  if (neck != null) {
    for (var y = 110; y < h; y++) {
      for (var x = 0; x < 60; x++) {
        px.setAll((y * w + x) * 4, [neck.$1, neck.$2, neck.$3]);
      }
    }
  }
  // 모델은 옷도 가끔 살로 본다 → 색으로 한 번 더 거른다.
  final body = _map((x, y) => y >= 110);
  final face = _map((x, y) => y >= 50 && y < 110);
  return measureParts(
    px,
    w,
    h,
    hair: hairMatte(
      px,
      w,
      h,
      hair: _map((x, y) => hair && y < 50),
      body: body,
      face: face,
      faces: const [_spots],
    ),
    body: body,
    face: face,
  );
}

const FaceSpots _spots = (width: 0.6, leftEye: Offset(0.36, 0.5), rightEye: Offset(0.64, 0.5));

Lab _through(LutTable t, (int, int, int) c) {
  final o = Float32List(3);
  t.sampleInto(c.$1 / 255, c.$2 / 255, c.$3 / 255, o);
  return labOf(o[0], o[1], o[2]);
}

Lab _lab((int, int, int) c) => labOf(c.$1 / 255, c.$2 / 255, c.$3 / 255);

class _Finder implements FacePartsFinder {
  const new(this.grid);

  final PartsGrid? grid;

  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async => grid;
}

/// 모델에 넣은 네모를 적어 둔다.
class _Boxes implements FacePartsFinder {
  new(this.grid);

  final PartsGrid grid;
  final boxes = <Rect>[];

  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async {
    boxes.add(box);
    return grid;
  }
}

class _Locator implements FaceLocator {
  const new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

FaceGeometry _geometry(Rect r) {
  List<Offset> ring(Offset c, double rx, double ry) => [
    for (var i = 0; i < 12; i++)
      c + Offset(math.cos(i * math.pi / 6) * rx, math.sin(i * math.pi / 6) * ry),
  ];
  return FaceGeometry(
    oval: ring(r.center, r.width / 2, r.height / 2),
    leftEye: ring(r.center - Offset(r.width / 5, r.height / 8), 0.03, 0.01),
    rightEye: ring(r.center + Offset(r.width / 5, -r.height / 8), 0.03, 0.01),
  );
}

void main() {
  group('염색 색', () {
    test('고르는 색과 그리는 색의 이름이 같다', () {
      final tool = ToolRegistry.builtIn[hairTool]!;
      expect(tool.params.firstWhere((p) => p.name == 'shade').values, hairShades.keys);
    });

    test('검은 머리: 밀크티는 밝고 따뜻하게, 라벤더는 보라로, 블루 블랙은 그대로 어둡다', () {
      final own = _lab(_hair);
      Lab dyed(String k) => _through(hairTable(hairShades[k]!, own.l), _hair);
      expect(dyed('hair_milk_tea').l, greaterThan(own.l + 0.15));
      expect(dyed('hair_milk_tea').b, greaterThan(0.03));
      expect(dyed('hair_lavender').b, lessThan(-0.02));
      expect(dyed('hair_blue_black').l, closeTo(own.l, 0.03));
    });

    test('어떤 색이든 그늘은 그늘, 윤기는 윤기로 남고 하얗게 타지 않는다', () {
      for (final MapEntry(:key, :value) in hairShades.entries) {
        for (final light in [0.15, 0.3, 0.55, 0.75]) {
          final t = hairTable(value, light);
          var before = -1.0;
          for (var i = 0; i <= 16; i++) {
            final v = i * 255 ~/ 16;
            final l = _through(t, (v, v, v)).l;
            expect(l, greaterThanOrEqualTo(before - 0.004), reason: '$key $light $i');
            expect(l, lessThan(0.93), reason: '$key $light $i');
            before = l;
          }
        }
      }
    });
  });

  group('목 톤', () {
    test('목이 얼굴 쪽으로 밝아지되 다 같아지지는 않고, 옷·얼굴은 그대로', () {
      final parts = _parts();
      final t = neckTable(parts.match!);
      final (face, neck, after) = (_lab(_face), _lab(_neck), _through(t, _neck));
      expect(after.l, inExclusiveRange(neck.l + 0.03, face.l));
      expect(_through(t, _cloth).l, closeTo(_lab(_cloth).l, 0.006));
      expect(_through(t, _face).l, closeTo(face.l, 0.02));
      // 목과 밝기가 비슷한 목도리들.
      for (final scarf in const [(150, 160, 190), (150, 150, 148), (120, 170, 130)]) {
        final (a, b) = (_lab(scarf), _through(t, scarf));
        expect((a.l - b.l).abs() + (a.a - b.a).abs() + (a.b - b.b).abs(), lessThan(0.01));
      }
    });

    test('턱 밑 그늘은 그늘로 남는다', () {
      final t = neckTable(_parts().match!);
      const shade = (118, 84, 68);
      final (lit, dark) = (
        _through(t, _neck).l - _lab(_neck).l,
        _through(t, shade).l - _lab(shade).l,
      );
      expect(dark, inExclusiveRange(0, lit));
    });

    test('이미 맞아 있거나 목이 안 보이면 할 게 없다', () {
      expect(_parts(neck: _face).match, isNull);
      final (w, h) = _size;
      final none = Uint8List(w * h);
      final p = measureParts(_photo(), w, h, hair: null, body: none, face: none);
      expect((p.hair, p.neck, p.match), (null, null, null));
    });
  });

  test('겹: 지도 밖은 비고, 안은 알파를 곱한 색', () {
    final (w, h) = _size;
    final parts = _parts();
    final px = dyePixels(_photo(), w, h, parts.tableOf('hair_red_wine')!, parts.hair!);
    expect(px.sublist((120 * w + 20) * 4, (120 * w + 20) * 4 + 4), everyElement(0));
    final i = (10 * w + 60) * 4;
    expect(px[i + 3], 255);
    expect(px[i], greaterThan(px[i + 1] + 20), reason: '붉은 색');
    for (var k = 0; k < px.length; k += 4) {
      expect(math.max(px[k], math.max(px[k + 1], px[k + 2])), lessThanOrEqualTo(px[k + 3]));
    }
  });

  group('앞머리·옆머리', () {
    /// 위는 머리, 아래는 이마. 이마로 가는 잔머리가 내려온다 — 모델은 256칸이라 잔머리를 못 보고 이마를 조금 먹는다.
    const w = 240;
    const h = 240;
    const line = 100;
    bool strand(int x, int y) => y >= line && y < line + 26 && x % 12 == 0;
    final photo = Uint8List(w * h * 4);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        // 눈썹.
        final brow = y > 172 && y < 178 && (x - 72).abs() < 20;
        final (r, g, b) = y < line || strand(x, y) || brow ? _hair : _face;
        photo.setAll((y * w + x) * 4, [r, g, b, 255]);
      }
    }
    Uint8List map(double Function(int y) at) => Uint8List.fromList([
      for (var y = 0; y < h; y++)
        for (var x = 0; x < w; x++) (at(y).clamp(0.0, 1.0) * 255).round(),
    ]);
    double hair(int y) => (line + 10 - y) / 16;
    final face = map((y) => 1 - hair(y));
    final parts = measureParts(
      photo,
      w,
      h,
      hair: hairMatte(
        photo,
        w,
        h,
        hair: map(hair),
        body: Uint8List(w * h),
        face: face,
        faces: const [(width: 0.8, leftEye: Offset(0.3, 0.8), rightEye: Offset(0.7, 0.8))],
      ),
      body: Uint8List(w * h),
      face: face,
    );
    final px = dyePixels(photo, w, h, parts.tableOf('hair_milk_tea')!, parts.hair!);
    Lab after(int x, int y) {
      final i = (y * w + x) * 4;
      final a = px[i + 3] / 255;
      double mix(int k) => (px[i + k] + photo[i + k] * (1 - a)) / 255;
      return labOf(mix(0), mix(1), mix(2));
    }

    test('이마는 살색 그대로 — 모델이 머리라고 먹은 데도', () {
      final own = _lab(_face);
      for (final y in [line + 2, line + 6, line + 14, line + 40]) {
        final c = after(66, y);
        expect((c.l - own.l).abs(), lessThan(0.02), reason: '$y');
        expect((c.b - own.b).abs(), lessThan(0.012), reason: '$y');
      }
    });

    test('가는 잔머리도 물들고, 얼굴과 맞닿은 뿌리는 조금 더 어둡다', () {
      final own = _lab(_hair);
      expect(after(72, line + 6).l, greaterThan(own.l + 0.08));
      final (root, top) = (after(66, line - 2), after(66, 20));
      expect(top.l, greaterThan(own.l + 0.15));
      expect(root.l, inExclusiveRange(own.l + 0.05, top.l - 0.01));
    });

    test('눈썹은 어두워도 그대로', () {
      expect(after(72, 175).l, closeTo(_lab(_hair).l, 0.01));
    });

    test('잘라 본 카드도 같은 자리에 물든다', () {
      final half = parts.cropped(const Rect.fromLTRB(0, 0, 1, 0.5)).hair!;
      expect(half.view, const Rect.fromLTRB(0, 0, 1, 0.5));
      expect(half.cropped(const Rect.fromLTRB(0, 0.5, 1, 1)).view.top, 0.25);
    });
  });

  test('모델에 넣을 자리: 얼굴 둘레만, 사진 밖으로 안 나간다', () {
    final one = partsBox([const Rect.fromLTWH(0.4, 0.4, 0.1, 0.1)], 1000, 1000);
    expect(one.left, closeTo(0.27, 1e-6));
    expect(one.bottom, closeTo(0.7, 1e-6));
    final edge = partsBox([const Rect.fromLTWH(0, 0, 0.6, 0.6)], 1000, 1000);
    expect(edge, const Rect.fromLTRB(0, 0, 1, 1));
  });

  test('점수 → 가능성: 합이 1', () {
    final v = softmax(Float32List.fromList([1, 5, 1, 1, 1, 1, 900, 0, 0, 0, 0, 0]));
    expect(v.sublist(0, 6).reduce((a, b) => a + b), closeTo(1, 1e-6));
    expect(v[1], greaterThan(0.9));
    expect(v[6], closeTo(1, 1e-6));
  });

  /// 모델 답 흉내: 위 머리카락, 가운데 얼굴, 아래 왼쪽 몸 살.
  PartsGrid grid({bool hair = true}) {
    const n = 32;
    final v = Float32List(n * n * PartsGrid.classes);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final (py, px) = ((y + 0.5) / n * 160, (x + 0.5) / n * 120);
        final k = py < 50
            ? (hair ? PartsGrid.hair : 0)
            : py < 110
            ? PartsGrid.face
            : px < 60
            ? PartsGrid.body
            : 4;
        v[(y * n + x) * PartsGrid.classes + k] = 1;
      }
    }
    return PartsGrid(n, v);
  }

  test('옷이 잰 네모 끝(사진 끝이 아닌 쪽)까지 닿으면 네모 밖으로 이어진다고 본다 (ADR 0079)', () {
    expect(wearCut(grid(), const Rect.fromLTRB(0, 0, 1, 1)), isFalse, reason: '사진 끝은 괜찮다');
    expect(wearCut(grid(), const Rect.fromLTRB(0, 0, 1, 0.8)), isTrue, reason: '아래가 잘렸다');
    expect(
      wearCut(grid(hair: false), const Rect.fromLTRB(0.1, 0, 1, 1)),
      isFalse,
      reason: '왼쪽 끝엔 옷이 없다',
    );
  });

  test('옷이 네모 밖으로 이어지면 사진 전체로 잰 답으로 옷 지도를 만들고, 그것도 없으면 안 만든다', () {
    final (w, h) = _size;
    const cut = Rect.fromLTRB(0, 0, 1, 0.8);
    final none = partsFrom(_photo(), w, h, grid(), cut, const [_spots]);
    expect(none.clothes, isNull, reason: '가슴께에서 끊긴 옷은 안 쓴다');
    final full = partsFrom(_photo(), w, h, grid(), cut, const [_spots], whole: grid());
    expect(full.clothes, isNotNull);
    final whole = partsFrom(_photo(), w, h, grid(), const Rect.fromLTRB(0, 0, 1, 1), const [
      _spots,
    ]);
    expect(whole.clothes, isNotNull, reason: '네모가 사진 전체면 그대로');
    // 전체 답의 옷은 사진 맨 아래 줄까지 (끊긴 네모 답은 0.8 에서 끝난다).
    final m = full.clothes!;
    expect(m.values[(m.height - 1) * m.width + m.width - 2], greaterThan(0));
  });

  test('여러 명이면 가장 큰 얼굴 둘레의 목만', () {
    final (w, h) = _size;
    const all = Rect.fromLTRB(0, 0, 1, 1);
    final alone = partsFrom(_photo(), w, h, grid(), all, const [_spots]);
    final far = partsFrom(_photo(), w, h, grid(), all, const [
      _spots,
    ], main: const Rect.fromLTWH(0.85, 0.2, 0.1, 0.1));
    int sum(PartMap? m) => m?.values.fold(0, (a, b) => a! + b) ?? 0;
    expect(sum(alone.neck), greaterThan(100000));
    expect(sum(far.neck), lessThan(sum(alone.neck) ~/ 20));
  });

  group('편집기', () {
    late Directory dir;
    late String path;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('tint');
      path = '${dir.path}/p.png';
      final (w, h) = _size;
      File(path).writeAsBytesSync(
        img.encodePng(
          img.Image.fromBytes(width: w, height: h, bytes: _photo().buffer, numChannels: 4),
        ),
      );
    });
    tearDown(() => dir.deleteSync(recursive: true));

    final face = _geometry(const Rect.fromLTRB(0.2, 0.32, 0.8, 0.68));

    TestApp app(PartsGrid? g) {
      final t = DateTime(2026, 12, 26);
      return TestApp(
        fullEngine: false,
        faceLocator: _Locator([face]),
        facePartsFinder: _Finder(g),
        projects: [
          Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
    }

    const args = EditorArgs(projectId: 'p1', category: ToolCategory.makeup);

    Future<void> settle(WidgetTester tester, bool Function() done) async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump(const Duration(milliseconds: 40));
      }
      expect(done(), isTrue);
    }

    testWidgets('색을 누르면 물들고, 없음을 누르면 돌아온다. 저장도 같은 색', (tester) async {
      final a = app(grid());
      await a.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
      );
      final c = a.container.read(editorControllerProvider(args).notifier);
      List<String> tools(ToolCategory k) => [for (final t in c.toolsIn(k)) t.id];
      await settle(tester, () => tools(ToolCategory.makeup).contains(hairTool));
      expect(tools(ToolCategory.beauty), contains(neckTool));
      c.openTool(ToolRegistry.builtIn[hairTool]!);
      await settle(
        tester,
        () => find.byKey(const ValueKey('editor.look.hair_choco.drawn')).evaluate().isNotEmpty,
      );
      expect(LiveRecipe.from(c.previewPlan).tints, isEmpty, reason: '열기만 해서는 안 물든다');
      await tester.tap(find.byKey(const ValueKey('editor.look.hair_milk_tea')));
      await tester.pump();
      expect(LiveRecipe.from(c.previewPlan).tints, [(key: 'hair_milk_tea', amount: 0.9)]);
      final plan = c.previewPlan;
      await tester.runAsync(() async {
        // 화면의 기억은 가짜 시계 안에 있어 여기서 못 기다린다 → 저장기를 새로 (같은 부품).
        final faces = FaceStore(_Locator([face]));
        final (px, w, _) =
            await DartExporter(
              faces: faces,
              parts: PartsStore(_Finder(grid()), faces.facesFor).partsFor,
            ).render(
              ExportRequest(sourcePath: path, plan: plan, outPath: '${dir.path}/o.png'),
              lens: CameraLens.rear,
            );
        int red(int x, int y) => px[(y * w + x) * 4];
        expect(red(60, 15), greaterThan(_hair.$1 + 40));
        expect(red(60, 80), closeTo(_face.$1, 3), reason: '얼굴은 그대로');
        expect(red(100, 150), closeTo(_cloth.$1, 3));
      });
      await tester.tap(find.byKey(const ValueKey('editor.look.none')));
      await tester.pump();
      expect(LiveRecipe.from(c.previewPlan).tints, isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('옷이 잰 네모 밖으로 이어질 때만 사진 전체로 한 번 더 잰다', (tester) async {
      Future<List<Rect>> boxes(FaceGeometry f) async {
        final finder = _Boxes(grid());
        final faces = FaceStore(_Locator([f]));
        final got = await tester.runAsync(() => PartsStore(finder, faces.facesFor).partsFor(path));
        expect(got?.clothes, isNotNull);
        return finder.boxes;
      }

      // 작은 얼굴(허리·전신 사진): 얼굴 둘레 네모가 사진 아래에 안 닿는다 → 전체로 한 번 더.
      final small = await boxes(_geometry(const Rect.fromLTRB(0.4, 0.08, 0.6, 0.2)));
      expect(small, hasLength(2));
      expect(small.last, const Rect.fromLTRB(0, 0, 1, 1));
      // 큰 얼굴(셀카): 네모가 사진 끝까지 → 한 번만.
      expect(await boxes(face), hasLength(1));
    });

    testWidgets('머리카락이 안 보이거나 모델이 못 돌면 도구가 없다', (tester) async {
      for (final g in [grid(hair: false), null]) {
        final a = app(g);
        await a.pump(
          tester,
          location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
        );
        final c = a.container.read(editorControllerProvider(args).notifier);
        await settle(tester, () => a.container.read(editorControllerProvider(args)).faces != null);
        for (var i = 0; i < 12; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
          await tester.pump(const Duration(milliseconds: 40));
        }
        expect([for (final t in c.toolsIn(ToolCategory.makeup)) t.id], isNot(contains(hairTool)));
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  test('필터를 같이 걸면 물든 머리도 필터 색을 받는다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final (w, h) = _size;
    final parts = _parts();
    final gray = LutTable(
      2,
      Float32List.fromList([
        for (var b = 0; b < 2; b++)
          for (var g = 0; g < 2; g++)
            for (var r = 0; r < 2; r++) ...List.filled(3, (r + g + b) / 3),
      ]),
    );
    final px = dyePixels(
      _photo(),
      w,
      h,
      parts.tableOf('hair_red_wine')!,
      parts.hair!,
      filter: gray,
    );
    final i = (10 * w + 60) * 4;
    expect(px[i], closeTo(px[i + 1], 1));
    expect(px[i + 1], closeTo(px[i + 2], 1));
  });

  // 진짜 모델: 부품 파일 자리를 알려 줄 때만 (.github/workflows/check.yml).
  test('진짜 모델이 머리카락과 얼굴을 찾는다', skip: Platform.environment['TFLITE_LIB_PATH'] == null, () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final bytes = File('assets/samples/people_01.webp').readAsBytesSync();
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    final g = (await LiteRtParts().find(image, const Rect.fromLTRB(0, 0, 1, 1)))!;
    double share(int k) {
      var n = 0;
      for (var i = 0; i < g.side * g.side; i++) {
        if (g.values[i * PartsGrid.classes + k] > 0.5) n++;
      }
      return n / (g.side * g.side);
    }

    expect(share(PartsGrid.hair), inInclusiveRange(0.1, 0.7));
    expect(share(PartsGrid.face), inInclusiveRange(0.05, 0.6));
  });
}
