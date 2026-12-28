import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/state/providers.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/face_parts.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/region_mask.dart';
import 'package:beautychange/features/editor/person_store.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/test_app.dart';

/// 배경 흐림 · 인물·배경 빛 (ADR 0051).
/// 시험 사진: 배경 = 가는 회색 줄무늬(흐리면 사라진다), 사람 = 가운데 빨간 줄무늬 네모.
const _w = 240;
const _h = 320;
const _person = Rect.fromLTRB(80, 80, 160, 320);

img.Image _photo() {
  final p = img.Image(width: _w, height: _h);
  for (final px in p) {
    final dark = (px.x ~/ 2).isEven;
    final inside = _person.contains(Offset(px.x + 0.5, px.y + 0.5));
    final v = dark ? 90 : 170;
    inside ? px.setRgb(dark ? 200 : 255, 20, 20) : px.setRgb(v, v, v);
  }
  return p;
}

class _Segmenter implements PersonSegmenter {
  new({this.none = false, this.whole = false, this.fail = false});

  final bool none;
  final bool whole;
  final bool fail;
  int calls = 0;

  @override
  Future<PersonMask?> segment(ui.Image image) async {
    calls++;
    if (fail) throw StateError('지도 실패');
    const n = 64;
    final out = Uint8List(n * n);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        final at = Offset((x + 0.5) / n * _w, (y + 0.5) / n * _h);
        out[y * n + x] = none ? 0 : (whole || _person.contains(at) ? 255 : 0);
      }
    }
    return PersonMask(n, n, out);
  }
}

RenderPlan _plan(List<(String, Map<String, Object?>)> ops) {
  var stack = EditStack.empty;
  for (final (i, (type, params)) in ops.indexed) {
    stack = stack.apply(EditOp(id: '$i', type: type, params: params, createdAt: DateTime(2026)));
  }
  return RenderPlan.build(stack);
}

/// 칸 안의 가로 이웃 밝기 차 평균 = 줄무늬가 얼마나 또렷한가.
double _detail(img.Image i, Rect r) {
  var sum = 0.0;
  var n = 0;
  for (var y = r.top.toInt(); y < r.bottom; y++) {
    for (var x = r.left.toInt(); x < r.right - 2; x++) {
      sum += (i.getPixel(x, y).r - i.getPixel(x + 2, y).r).abs();
      n++;
    }
  }
  return sum / n;
}

({double r, double g, double b}) _mean(img.Image i, Rect rect) {
  var (r, g, b, n) = (0.0, 0.0, 0.0, 0);
  for (var y = rect.top.toInt(); y < rect.bottom; y++) {
    for (var x = rect.left.toInt(); x < rect.right; x++) {
      final p = i.getPixel(x, y);
      r += p.r;
      g += p.g;
      b += p.b;
      n++;
    }
  }
  return (r: r / n, g: g / n, b: b / n);
}

const _bgFar = Rect.fromLTRB(8, 120, 48, 280);
const _bgNear = Rect.fromLTRB(70, 120, 77, 300);
const _inside = Rect.fromLTRB(92, 110, 148, 300);

void main() {
  late Directory dir;
  late String photo;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('depth');
    photo = '${dir.path}/p.png';
    File(photo).writeAsBytesSync(img.encodePng(_photo()));
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('저장한 그림', () {
    Future<img.Image> save(
      WidgetTester tester,
      List<(String, Map<String, Object?>)> ops, {
      PersonSegmenter? segmenter,
      FaceParts? parts,
    }) async {
      final out = '${dir.path}/out${ops.hashCode}.png';
      await tester.runAsync(
        () =>
            DartExporter(
              person: PersonStore(segmenter ?? _Segmenter()).maskFor,
              parts: parts == null ? null : (_) async => parts,
            ).export(
              ExportRequest(
                sourcePath: photo,
                plan: _plan(ops),
                outPath: out,
                format: ImageFormat.png,
              ),
            ),
      );
      return img.decodePng(File(out).readAsBytesSync())!;
    }

    testWidgets('배경 줄무늬만 흐려지고 사람은 또렷하다', (tester) async {
      final before = _photo();
      final after = await save(tester, [
        (blurTool, {'amount': 80}),
      ]);
      expect(_detail(after, _bgFar), lessThan(_detail(before, _bgFar) * 0.15));
      expect(_detail(after, _inside), greaterThan(_detail(before, _inside) * 0.9));
    });

    testWidgets('사람 둘레 배경에 사람 색이 번지지 않고, 어둡거나 비지도 않는다', (tester) async {
      final after = await save(tester, [
        (blurTool, {'amount': 100}),
      ]);
      final near = _mean(after, _bgNear);
      final far = _mean(after, _bgFar);
      expect(near.r - near.g, lessThan(12), reason: '빨간 후광');
      expect(_detail(after, _bgNear), lessThan(12), reason: '둘레에 원래 줄무늬가 비친다');
      expect((near.g - far.g).abs(), lessThan(10), reason: '둘레가 어둡다');
      // 사람 가장자리에 흐린 배경이 덮이지도 않는다.
      final edge = _mean(after, const Rect.fromLTRB(83, 120, 87, 300));
      expect(edge.r - edge.g, greaterThan(185), reason: '사람 가장자리가 배경에 먹혔다');
      // 사진 테두리도 비치지 않는다.
      for (final (x, y) in const [(0, 0), (_w - 1, 0), (0, _h - 1), (_w - 1, _h - 1), (0, 160)]) {
        expect(after.getPixel(x, y).g, inInclusiveRange(105, 155), reason: '($x,$y)');
        expect(after.getPixel(x, y).a, 255);
      }
      expect(_detail(after, const Rect.fromLTRB(0, 0, 8, 6)), lessThan(10), reason: '모서리만 또렷하다');
    });

    testWidgets('더 올리면 더 흐려진다', (tester) async {
      final weak = await save(tester, [
        (blurTool, {'amount': 5}),
      ]);
      final strong = await save(tester, [
        (blurTool, {'amount': 100}),
      ]);
      final edge = Rect.fromLTRB(0, 0, _w.toDouble(), 40);
      expect(_detail(weak, edge), greaterThan(_detail(strong, edge)));
      expect(depthSigma(1), greaterThan(depthSigma(0.05) * 3));
    });

    testWidgets('인물 밝기는 사람만, 배경 밝기는 배경만 움직인다', (tester) async {
      final before = _photo();
      final subject = await save(tester, [
        (regionTool, {'personBrightness': 50}),
      ]);
      expect(_mean(subject, _inside).g, greaterThan(_mean(before, _inside).g + 8));
      expect((_mean(subject, _bgFar).g - _mean(before, _bgFar).g).abs(), lessThan(1.5));
      // 사람 안의 아주 어두운 데(머리카락)는 뿌옇게 뜨지 않는다: 몇 배로만 밝아진다.
      expect(_mean(subject, _inside).g, lessThan(_mean(before, _inside).g * 1.6));
      final back = await save(tester, [
        (regionTool, {'backgroundBrightness': -50}),
      ]);
      expect(_mean(back, _bgFar).g, lessThan(_mean(before, _bgFar).g - 25));
      expect((_mean(back, _inside).r - _mean(before, _inside).r).abs(), lessThan(1.5));
    });

    testWidgets('부분 보정의 색온도·채도·대비는 고른 부분만 바꾼다 (ADR 0079)', (tester) async {
      final before = _photo();
      final warm = await save(tester, [
        (regionTool, {'backgroundTemperature': 50}),
      ]);
      final bg0 = _mean(before, _bgFar);
      final bg1 = _mean(warm, _bgFar);
      expect(bg1.r - bg1.b, greaterThan(bg0.r - bg0.b + 25), reason: '배경이 따뜻해진다');
      expect(
        (_mean(warm, _inside).b - _mean(before, _inside).b).abs(),
        lessThan(1.5),
        reason: '사람은 그대로',
      );
      final dull = await save(tester, [
        (regionTool, {'personSaturation': -50}),
      ]);
      expect(
        _mean(dull, _inside).g,
        greaterThan(_mean(before, _inside).g + 40),
        reason: '빨강이 옅어진다',
      );
      expect((_mean(dull, _bgFar).r - bg0.r).abs(), lessThan(1.5), reason: '배경은 그대로');
      final flat = await save(tester, [
        (regionTool, {'backgroundContrast': -50}),
      ]);
      expect(
        _detail(flat, _bgFar),
        lessThan(_detail(before, _bgFar) * 0.6),
        reason: '배경 줄무늬가 옅어진다',
      );
    });

    testWidgets('옷 색상은 옷 지도 안만 돌리고, 사람 지도 밖(배경)의 옷 지도는 무시한다', (tester) async {
      // 옷 = 사진 아래쪽 반 (사람 밖까지 넓게) — 사람 안 아래쪽만 바뀌어야 한다.
      final wear = Uint8List(_w * _h);
      for (var i = _w * _h ~/ 2; i < wear.length; i++) {
        wear[i] = 255;
      }
      final parts = FaceParts(clothes: PartMap(_w, _h, wear));
      final before = _photo();
      final got = await save(tester, [
        (regionTool, {'clothesHue': 50}),
      ], parts: parts);
      const low = Rect.fromLTRB(92, 200, 148, 300);
      const high = Rect.fromLTRB(92, 110, 148, 150);
      const bgLow = Rect.fromLTRB(8, 200, 48, 300);
      final (b, g) = (_mean(before, low), _mean(got, low));
      expect((g.r - b.r).abs() + (g.g - b.g).abs(), greaterThan(80), reason: '빨간 옷 색이 돌아간다');
      expect(
        (_mean(got, high).g - _mean(before, high).g).abs(),
        lessThan(1.5),
        reason: '위쪽(옷 아님)은 그대로',
      );
      expect(
        (_mean(got, bgLow).r - _mean(before, bgLow).r).abs(),
        lessThan(1.5),
        reason: '배경은 그대로',
      );
    });

    testWidgets('사람이 없거나 지도를 못 만들면 사진은 그대로다', (tester) async {
      final plain = await save(tester, []);
      for (final s in [_Segmenter(none: true), _Segmenter(whole: true), _Segmenter(fail: true)]) {
        final got = await save(tester, [
          (blurTool, {'amount': 100}),
          (regionTool, {'personBrightness': 50, 'backgroundBrightness': -50}),
        ], segmenter: s);
        expect(got.toUint8List(), plain.toUint8List());
      }
    });

    testWidgets('돌리고 뒤집고 자르고 다리를 늘려도 지도가 사람을 따라간다', (tester) async {
      for (final geo in <(String, Map<String, Object?>)>[
        ('edit.rotate', {'angle': 90, 'flipH': true}),
        (
          'edit.crop',
          {
            'rect': {'x': 0.2, 'y': 0.2, 'w': 0.7, 'h': 0.7},
          },
        ),
        (legsTool, {'amount': 100, 'band': legsBandValue(0.4, 0.9)}),
        (perspectiveTool, {'vertical': 90, 'horizontal': -60}),
      ]) {
        final r = LiveRecipe.from(_plan([geo]));
        final base = await save(tester, [geo]);
        final blur = await save(tester, [
          geo,
          (blurTool, {'amount': 100}),
        ]);
        expect((blur.width, blur.height), (base.width, base.height), reason: geo.$1);
        final size = Size(blur.width.toDouble(), blur.height.toDouble());
        // 사람 안 = 원래 그대로, 바로 바깥 = 빨갛지 않다.
        for (final (u, v, inside) in const [
          (0.5, 0.275, true),
          (0.37, 0.6, true),
          (0.63, 0.8, true),
          (0.5, 0.21, false),
          (0.29, 0.6, false),
          (0.71, 0.6, false),
        ]) {
          final o = r.baseToOut(_w, _h, size, u, v);
          final at = Rect.fromCenter(center: o, width: 6, height: 6);
          // 잘려 나간 자리는 볼 것이 없다.
          if (!(Offset.zero & size).deflate(4).contains(o)) continue;
          final (a, b) = (_mean(blur, at), _mean(base, at));
          if (inside) {
            expect((a.r - b.r).abs(), lessThan(14), reason: '${geo.$1} ($u,$v)');
            expect(a.r - a.g, greaterThan(150), reason: '${geo.$1} ($u,$v)');
          } else {
            expect(a.r - a.g, lessThan(20), reason: '${geo.$1} ($u,$v)');
            expect(_detail(blur, at), lessThan(20), reason: '${geo.$1} ($u,$v)');
          }
        }
      }
    });
  });

  testWidgets('화면에 보이는 것과 저장한 것이 같다', (tester) async {
    final plan = _plan([
      (blurTool, {'amount': 70}),
      (
        regionTool,
        {
          'personBrightness': 30,
          'backgroundBrightness': -30,
          'backgroundSaturation': -40,
          'personTemperature': 20,
        },
      ),
    ]);
    final store = PersonStore(_Segmenter());
    final person = (await tester.runAsync(() => store.maskFor(photo)))!;
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: _w.toDouble(),
            height: _h.toDouble(),
            child: RepaintBoundary(
              key: key,
              child: LivePhoto(sourcePath: photo, plan: plan, person: person, luts: LutCache()),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    final screen = (await tester.runAsync(() async {
      final image = await (key.currentContext!.findRenderObject()! as RenderRepaintBoundary)
          .toImage();
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return img.decodePng(data!.buffer.asUint8List())!;
    }))!;
    final out = '${dir.path}/same.png';
    await tester.runAsync(
      () => DartExporter(
        person: store.maskFor,
      ).export(ExportRequest(sourcePath: photo, plan: plan, outPath: out, format: ImageFormat.png)),
    );
    final saved = img.decodePng(File(out).readAsBytesSync())!;
    for (final r in const [_bgFar, _bgNear, _inside]) {
      final (a, b) = (_mean(screen, r), _mean(saved, r));
      expect((a.r - b.r).abs(), lessThan(3));
      expect((a.g - b.g).abs(), lessThan(3));
      // 2픽셀 줄무늬는 화면에 맞추는 동안 (보정이 없어도) 조금 눅는다 → 흐린 데·또렷한 데가 같은지만 본다.
      expect(_detail(screen, r) > 20, _detail(saved, r) > 20, reason: '$r');
    }
  });

  group('사람 지도 창고', () {
    testWidgets('같은 사진은 한 번만 만들고, 오래된 것부터 놓는다', (tester) async {
      final seg = _Segmenter();
      final store = PersonStore(seg);
      final paths = [for (var i = 0; i < 4; i++) File(photo).copySync('${dir.path}/$i.png').path];
      await tester.runAsync(() async {
        final (a, b) = await (store.maskFor(paths[0]), store.maskFor(paths[0])).wait;
        expect(identical(a, b), isTrue);
        expect(seg.calls, 1);
        final first = a!;
        for (final p in paths.skip(1)) {
          await store.maskFor(p);
        }
        expect(store.cached(paths[0]), isNull);
        expect(first.debugDisposed, isTrue);
        expect(store.cached(paths[3]), isNotNull);
        // 놓은 사진을 다시 열면 새로 만든다.
        expect((await store.maskFor(paths[0]))!.debugDisposed, isFalse);
        expect(seg.calls, 5);
      });
    });
  });

  group('편집기', () {
    Future<EditorController> open(
      WidgetTester tester,
      PersonSegmenter segmenter, {
      FaceParts? parts,
    }) async {
      final app = TestApp(
        fullEngine: false,
        extraOverrides: [
          personSegmenterProvider.overrideWithValue(segmenter),
          if (parts != null) partsStoreProvider.overrideWithValue(_Parts(parts)),
        ],
        projects: [
          Project(
            id: 'p',
            sourcePath: photo,
            stack: EditStack.empty,
            createdAt: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        ],
      );
      await app.pump(tester, location: Routes.editorWith(project: 'p'));
      const args = EditorArgs(projectId: 'p');
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
        final s = app.container.read(editorControllerProvider(args));
        if (s.person != null && find.byKey(const ValueKey('editor.live')).evaluate().isNotEmpty) {
          break;
        }
      }
      final c = app.container.read(editorControllerProvider(args).notifier);
      return c;
    }

    testWidgets('사람이 있으면 두 도구가 보이고, 열어서 끌면 값이 남는다', (tester) async {
      final c = await open(tester, _Segmenter());
      expect(c.toolsIn(ToolCategory.edit).map((t) => t.id), contains(blurTool));
      expect(c.toolsIn(ToolCategory.adjust).map((t) => t.id), contains(regionTool));
      c.openTool(ToolRegistry.builtIn[blurTool]!);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(Slider), findsWidgets);
    });

    testWidgets('부분 보정 판: 알약으로 부분을 고르고, 바꾼 부분엔 점, 두 번 누르면 처음으로', (tester) async {
      final c = await open(tester, _Segmenter());
      expect(c.regions, [Region.person, Region.background], reason: '머리·옷 지도는 아직 없다');
      c.openTool(ToolRegistry.builtIn[regionTool]!);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('region.person')), findsOneWidget);
      expect(find.byKey(const ValueKey('region.hair')), findsNothing, reason: '못 하는 알약은 안 띄운다');
      expect(find.byKey(const ValueKey('deck.item.personBrightness')), findsOneWidget);
      expect(find.byKey(const ValueKey('deck.item.personHue')), findsNothing, reason: '색상은 옷만');
      await tester.tap(find.byKey(const ValueKey('region.background')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deck.item.backgroundBrightness')), findsOneWidget);
      c.setParam('backgroundSaturation', -30);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('region.background.changed')), findsOneWidget);
      expect(find.byKey(const ValueKey('region.person.changed')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('region.background')));
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(find.byKey(const ValueKey('region.background')));
      await tester.pumpAndSettle();
      expect(c.state.draft!.params['backgroundSaturation'], 0);
      expect(find.byKey(const ValueKey('region.background.changed')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('머리·옷 지도가 있으면 머리·옷 알약도 뜨고, 옷엔 색상 칸이 있다', (tester) async {
      final wear = Uint8List(_w * _h)..fillRange(_w * _h ~/ 2, _w * _h, 255);
      final c = await open(tester, _Segmenter(), parts: FaceParts(clothes: PartMap(_w, _h, wear)));
      expect(c.regions, [Region.person, Region.clothes, Region.background], reason: '머리 지도는 없다');
      c.openTool(ToolRegistry.builtIn[regionTool]!);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('region.hair')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('region.clothes')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('deck.item.clothesHue')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('사람이 없는 사진엔 두 도구가 안 보인다', (tester) async {
      final c = await open(tester, _Segmenter(none: true));
      expect(c.toolsIn(ToolCategory.edit).map((t) => t.id), isNot(contains(blurTool)));
      expect(c.toolsIn(ToolCategory.adjust).map((t) => t.id), isNot(contains(regionTool)));
    });
  });

  test('부분 보정 지도: 빨강 = 사람 그대로, 초록 = 머리, 파랑 = 옷 × 사람 (ADR 0079)', () {
    // 2×1 사람 지도: 왼쪽은 사람(200), 오른쪽은 배경(0).
    final person = Uint8List.fromList([200, 200, 200, 255, 0, 0, 0, 255]);
    final out = regionMaskPixels(
      person,
      2,
      1,
      hair: (Uint8List.fromList([90, 90]), 2, 1, null),
      clothes: (Uint8List.fromList([255, 255]), 2, 1, null),
    );
    expect(out, [200, 90, 200, 255, 0, 90, 0, 255]);
    expect(regionMaskPixels(person, 2, 1), [200, 0, 0, 255, 0, 0, 0, 255], reason: '지도가 없으면 0');
  });
}

/// 머리·옷 지도를 정해 둔 창고 (모델 없이).
class _Parts extends PartsStore {
  new(this.parts) : super(_NoFinder(), (_) async => const []);

  final FaceParts parts;

  @override
  Future<FaceParts?> partsFor(String path) async => parts;
}

class _NoFinder implements FacePartsFinder {
  @override
  Future<PartsGrid?> find(ui.Image upright, Rect box) async => null;
}
