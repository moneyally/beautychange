import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';

/// 꾸미기 그리기 (ADR 0042): 자리 계산, 프레임, 모자이크, 미리보기 = 저장.
void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('decor'));
  tearDown(() => dir.deleteSync(recursive: true));

  RenderPlan plan(Map<String, Map<String, Object?>> ops) => RenderPlan.build(
    ops.entries.fold(
      EditStack.empty,
      (s, e) => s.apply(
        EditOp(id: e.key, type: e.key, params: e.value, createdAt: DateTime(2026, 12, 25)),
      ),
    ),
  );

  /// 한 픽셀씩 번갈아 검정·흰색인 세로 줄, 왼쪽 절반은 빨강 기운·오른쪽 절반은 파랑 기운.
  String stripes({int w = 400, int h = 300}) {
    final im = img.Image(width: w, height: h);
    for (final p in im) {
      final on = p.x.isEven ? 255 : 0;
      p
        ..r = p.x < w / 2 ? 255 : on
        ..g = on
        ..b = p.x < w / 2 ? on : 255;
    }
    final path = '${dir.path}/s$w.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    return path;
  }

  String flat({int w = 400, int h = 300}) {
    final im = img.Image(width: w, height: h)..clear(img.ColorRgb8(90, 140, 120));
    final path = '${dir.path}/f$w.png';
    File(path).writeAsBytesSync(img.encodePng(im));
    return path;
  }

  Future<img.Image> save(WidgetTester tester, String src, RenderPlan p, {int limit = 0}) async {
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(
          sourcePath: src,
          plan: p,
          outPath: out,
          format: ImageFormat.png,
          maxLongEdge: limit,
        ),
      ),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  DecorSpace space(LiveRecipe r, Size out) =>
      DecorSpace(recipe: r, baseW: 400, baseH: 300, outer: out, frame: r.frame);

  group('자리', () {
    final cases = <String, Map<String, Map<String, Object?>>>{
      '그대로': {},
      '돌림': {
        'edit.rotate': {'angle': 90},
      },
      '뒤집음': {
        'edit.rotate': {'angle': 0, 'flipH': true},
      },
      '돌리고 뒤집고 자름': {
        'edit.rotate': {'angle': 270, 'flipH': true},
        'edit.crop': {
          'rect': {'x': 0.1, 'y': 0.2, 'w': 0.6, 'h': 0.5},
        },
      },
      '프레임': {
        'overlay.frame': {'frame': 'instant', 'size': 80},
      },
    };
    for (final MapEntry(key: name, value: ops) in cases.entries) {
      test('$name: 화면 자리 ↔ 원본 자리가 맞아떨어진다', () {
        final r = LiveRecipe.from(plan(ops));
        final o = r.outputSize(400, 300);
        final s = space(r, framedSize(r.frame, Size(o.w.toDouble(), o.h.toDouble())));
        for (final p in const [Offset(0.2, 0.3), Offset(0.7, 0.9), Offset(-0.05, 1.05)]) {
          expect((s.toBase(s.toOut(p.dx, p.dy)) - p).distance, lessThan(1e-9));
        }
        for (final a in [0.0, 0.4, -1.2, 3.0]) {
          expect(s.angleOut(s.angleBase(a)), closeTo(a, 1e-9));
        }
      });
    }

    test('사진을 자르거나 돌려도 글자 크기는 사진에 붙어 있다', () {
      const l = DecorLayer(n: 1, x: 0.5, y: 0.5, size: 0.1, text: '봄');
      double tall(Map<String, Map<String, Object?>> ops) {
        final r = LiveRecipe.from(plan(ops));
        final o = r.outputSize(400, 300);
        return space(r, Size(o.w.toDouble(), o.h.toDouble())).boxOf(l).size.height;
      }

      final base = tall(const {});
      expect(tall(cases['돌리고 뒤집고 자름']!), closeTo(base, base * 0.02));
    });

    test('기운 것도 기운 상자 안만 잡히고, 작은 것은 손가락만큼은 잡힌다', () {
      const long = LayerBox(center: Offset(100, 100), size: Size(120, 10), angle: math.pi / 4);
      expect(long.hit(const Offset(135, 135), reach: 0), isTrue);
      expect(long.hit(const Offset(135, 65), reach: 0), isFalse);
      const tiny = LayerBox(center: Offset(100, 100), size: Size(4, 4), angle: 0);
      expect(tiny.hit(const Offset(118, 100)), isTrue);
      expect(tiny.hit(const Offset(140, 100)), isFalse);
    });
  });

  group('프레임', () {
    final kinds = ToolRegistry.builtIn[frameTool]!.params
        .firstWhere((p) => p.name == 'frame')
        .values
        .where((k) => k != 'none')
        .toList();

    testWidgets('모든 프레임: 사진을 덮지 않고 종이만 넓어진다 (저장)', (tester) async {
      final src = flat();
      for (final kind in kinds) {
        final p = plan({
          frameTool: {'frame': kind, 'color': '#D9E8FF', 'size': 50},
        });
        final o = await save(tester, src, p);
        final want = framedSize(frameOf(p), const Size(400, 300));
        expect(o.width, closeTo(want.width, 1), reason: kind);
        expect(o.height, closeTo(want.height, 1), reason: kind);
        final inner = photoIn(frameOf(p), const Size(400, 300), want);
        final mid = o.getPixel(inner.center.dx.round(), inner.center.dy.round());
        expect((mid.r, mid.g, mid.b), (90, 140, 120), reason: kind);
        final edge = o.getPixel(1, o.height - 2);
        expect(
          (edge.r, edge.g, edge.b),
          kind == 'film' ? (18, 18, 20) : (217, 232, 255),
          reason: kind,
        );
      }
    });

    testWidgets('프레임을 둘러도 저장 상한을 넘지 않는다', (tester) async {
      final o = await save(
        tester,
        flat(),
        plan({
          frameTool: {'frame': 'instant', 'size': 100},
        }),
        limit: 300,
      );
      expect(math.max(o.width, o.height), lessThanOrEqualTo(300));
      expect(math.max(o.width, o.height), greaterThan(290));
    });

    test('없음이면 여백도 없다', () {
      expect(
        frameOf(
          plan({
            frameTool: {'frame': 'none'},
          }),
        ),
        isNull,
      );
      expect(framedSize(null, const Size(4, 3)), const Size(4, 3));
    });
  });

  group('그리기', () {
    Map<String, Object?> line(DrawPen pen, {double y = 0.5, double r = 0.02, Color? color}) =>
        DrawStroke(
          pen: pen,
          color: color ?? const Color(0xFFFF0000),
          r: r,
          points: [for (var i = 0; i <= 10; i++) Offset(0.2 + 0.06 * i, y)],
        ).toJson();
    RenderPlan draw(List<Map<String, Object?>> strokes) => plan({
      drawTool: {'strokes': strokes},
    });

    testWidgets('펜마다 다르게 그려지고, 지우개는 그린 것만 지운다 (저장)', (tester) async {
      final src = flat();
      final blank = await save(tester, src, plan(const {}));
      // 바탕은 푸르스름한 회색(-30)이라 0 이면 물들지 않은 것.
      num red(img.Image o, int x, int y) => o.getPixel(x, y).r - o.getPixel(x, y).b + 30;
      final pen = await save(tester, src, draw([line(DrawPen.pen)]));
      expect(red(pen, 200, 150), greaterThan(230));
      expect(red(pen, 200, 200), lessThan(6), reason: '획 밖은 사진 그대로');
      final marker = await save(tester, src, draw([line(DrawPen.marker)]));
      expect(red(marker, 200, 150), inInclusiveRange(60, 220), reason: '형광펜은 비친다');
      expect(red(marker, 200, 165), greaterThan(60), reason: '펜보다 넓다');
      final neon = await save(tester, src, draw([line(DrawPen.neon)]));
      expect(neon.getPixel(200, 150).b, greaterThan(180), reason: '네온 심은 거의 희다');
      expect(red(neon, 200, 162), greaterThan(30), reason: '둘레로 색이 번진다');
      final crayon = await save(tester, src, draw([line(DrawPen.crayon)]));
      final along = {for (var x = 110; x < 300; x++) red(crayon, x, 146).round()};
      expect(along.length, greaterThan(20), reason: '크레용은 고르지 않은 결');
      final again = await save(tester, src, draw([line(DrawPen.crayon)]));
      expect(again.getBytes(), crayon.getBytes(), reason: '같은 획은 늘 같은 결 (미리보기 = 저장)');

      final erased = await save(
        tester,
        src,
        draw([line(DrawPen.pen), line(DrawPen.erase, r: 0.05)]),
      );
      expect(red(erased, 200, 150), lessThan(6));
      expect(
        (erased.getPixel(200, 150).g - blank.getPixel(200, 150).g).abs(),
        lessThanOrEqualTo(3),
        reason: '사진은 그대로',
      );
    });

    test('획은 저장했다 읽어도 같고, 깨진 값은 그 획만 뺀다', () {
      final s = DrawStroke.parse(line(DrawPen.neon, color: const Color(0xFF3D7BFF)))!;
      expect(DrawStroke.parse(s.toJson()), s);
      expect(s.color, const Color(0xFF3D7BFF));
      for (final bad in <Object?>[
        null,
        {
          'r': 'x',
          'p': [0.1, 0.1],
        },
        {'r': 0.01, 'p': <Object>[]},
        {
          'r': 0.01,
          'p': [0.1, double.nan],
        },
      ]) {
        expect(DrawStroke.parse(bad), isNull, reason: '$bad');
      }
      final p = draw([
        line(DrawPen.pen),
        {
          'r': 0,
          'p': [0.1, 0.1],
        },
      ]);
      expect(drawOf(p), hasLength(1));
    });
  });

  group('모자이크', () {
    Map<String, Object?> stroke(MosaicMode m, {double y = 0.5, int strength = 50}) => MosaicStroke(
      mode: m,
      r: 0.12,
      cells: MosaicStroke.cellsFor(strength),
      points: [Offset(0.25, y), Offset(0.75, y)],
    ).toJson();
    RenderPlan hide(List<Map<String, Object?>> strokes) => plan({
      mosaicTool: {'strokes': strokes},
    });

    /// 가로로 이웃한 두 픽셀의 가장 큰 차이 = 줄무늬가 남았나 (원래는 255, 칸 사이 색 차이는 조금 있다).
    int sharp(img.Image o, int y, int from, int to) {
      var worst = 0;
      for (var x = from; x < to; x++) {
        final (a, b) = (o.getPixel(x, y), o.getPixel(x + 1, y));
        worst = math.max(worst, (a.g - b.g).abs().round());
      }
      return worst;
    }

    testWidgets('가린 자리엔 원래 무늬가 남지 않고, 둘레는 그대로다 (저장)', (tester) async {
      final src = stripes();
      for (final m in [MosaicMode.pixel, MosaicMode.blur]) {
        for (final strength in [0, 100]) {
          final o = await save(tester, src, hide([stroke(m, strength: strength)]));
          expect(sharp(o, 150, 110, 290), lessThan(64), reason: '${m.name} $strength');
          expect(sharp(o, 60, 110, 290), 255, reason: '둘레');
          // 색은 둘레와 이어진다: 왼쪽은 붉고 오른쪽은 푸르다 (회색 칸이 아니다).
          final (l, r) = (o.getPixel(130, 150), o.getPixel(270, 150));
          expect(l.r - l.b, greaterThan(60), reason: m.name);
          expect(r.b - r.r, greaterThan(60), reason: m.name);
        }
      }
    });

    testWidgets('지우개는 가린 것만 걷어 내고 사진을 되돌린다', (tester) async {
      final o = await save(
        tester,
        stripes(),
        hide([stroke(MosaicMode.pixel), stroke(MosaicMode.erase, y: 0.4)]),
      );
      expect(sharp(o, 120, 110, 290), 255);
      expect(sharp(o, 175, 110, 290), lessThan(64));
    });

    testWidgets('칸 그림을 못 만들어도 사진이 비치지 않는다', (tester) async {
      await tester.runAsync(() async {
        final rec = ui.PictureRecorder();
        final canvas = Canvas(rec)..drawColor(const Color(0xFFFF0000), BlendMode.src);
        paintMosaic(
          canvas,
          const Size(400, 300),
          [MosaicStroke.parse(stroke(MosaicMode.pixel))!],
          const {},
          toOut: (x, y) => Offset(x * 400, y * 300),
          unit: 400,
        );
        final im = await rec.endRecording().toImage(400, 300);
        final px = (await im.toByteData())!;
        const at = (150 * 400 + 200) * 4;
        expect(px.getUint8(at), lessThan(200));
        expect(px.getUint8(at + 1), greaterThan(100));
      });
    });

    test('얼굴 가리기는 기울어진 얼굴도 윤곽을 다 덮는다', () {
      for (final tilt in [0.0, 0.5, -0.8]) {
        final f = testFace(tilt: tilt, size: 0.6);
        final s = faceStroke(f, 300, 300, mode: MosaicMode.pixel, strength: 50);
        final (a, b) = (s.points.first, s.points.last);
        for (final p in [...f.oval, ...f.leftEye, ...f.rightEye, ...f.mouth]) {
          final ab = b - a;
          final k = ab.distanceSquared == 0
              ? 0.0
              : (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
          expect((p - (a + ab * k)).distance, lessThan(s.r * 1.12), reason: '$tilt $p');
        }
        for (final p in [...f.leftEye, ...f.rightEye, ...f.mouth]) {
          final ab = b - a;
          final k = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(
            0.0,
            1.0,
          );
          expect((p - (a + ab * k)).distance, lessThan(s.r), reason: '눈·입 $tilt');
        }
      }
    });

    test('획을 저장했다 다시 읽으면 그대로고, 모양이 틀리면 버린다', () {
      final j = stroke(MosaicMode.blur);
      expect(MosaicStroke.parse(j)!.toJson(), j);
      expect(MosaicStroke.parse({...j, 'p': <Object?>[]}), isNull);
      expect(MosaicStroke.parse({...j, 'r': -1}), isNull);
      expect(MosaicStroke.parse({...j, 'c': 9999})!.cells, 60);
    });
  });

  testWidgets('미리보기와 저장이 같은 그림이다 (모자이크·프레임·글자·스티커, 돌리고 자른 사진)', (tester) async {
    final heart = builtInStickers.firstWhere((s) => s.group == 'heart').id;
    final p = plan({
      'edit.rotate': {'angle': 90, 'flipH': true},
      'edit.crop': {
        'rect': {'x': 0.1, 'y': 0.1, 'w': 0.8, 'h': 0.8},
      },
      mosaicTool: {
        'strokes': [
          MosaicStroke(
            mode: MosaicMode.pixel,
            r: 0.12,
            cells: MosaicStroke.cellsFor(50),
            points: const [Offset(0.3, 0.3), Offset(0.6, 0.35)],
          ).toJson(),
        ],
      },
      frameTool: {'frame': 'tape', 'color': '#FFD9E3', 'size': 70},
      textTool: {
        'layers': [
          const DecorLayer(
            n: 1,
            x: 0.5,
            y: 0.6,
            size: 0.12,
            turn: 0.3,
            text: '봄날\n산책',
            style: DecorStyle.box,
            color: '#FF4D7D',
          ).toJson(),
        ],
      },
      stickerTool: {
        'layers': [DecorLayer(n: 1, x: 0.25, y: 0.75, size: 0.25, sticker: heart, z: 1).toJson()],
      },
    });
    final src = flat();
    await tester.runAsync(() => stickerImages.load(decorLayersOf(p)));
    final saved = await save(tester, src, p);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(saved.width.toDouble(), saved.height.toDouble());
    addTearDown(tester.view.reset);
    final shot = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: shot,
          child: LivePhoto(sourcePath: src, plan: p, luts: LutCache()),
        ),
      ),
    );
    for (var i = 0; i < 40; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
      await tester.pump(const Duration(milliseconds: 25));
    }
    late img.Image seen;
    await tester.runAsync(() async {
      final im = await (shot.currentContext!.findRenderObject()! as RenderRepaintBoundary)
          .toImage();
      final px = await im.toByteData();
      seen = img.Image.fromBytes(
        width: im.width,
        height: im.height,
        bytes: px!.buffer,
        numChannels: 4,
      );
    });
    expect((seen.width, seen.height), (saved.width, saved.height));
    var far = 0;
    var painted = 0;
    // 맨 가장자리는 화면에만 있는 종이 끝 줄이라 뺀다.
    for (var y = 2; y < saved.height - 2; y++) {
      for (var x = 2; x < saved.width - 2; x++) {
        final (a, b) = (saved.getPixel(x, y), seen.getPixel(x, y));
        final d = math.max((a.r - b.r).abs(), math.max((a.g - b.g).abs(), (a.b - b.b).abs()));
        if (d > 40) far++;
        if ((a.r - 90).abs() + (a.g - 140).abs() + (a.b - 120).abs() > 60) painted++;
      }
    }
    final all = saved.width * saved.height;
    expect(painted / all, greaterThan(0.2), reason: '무언가 그려졌다');
    expect(far / all, lessThan(0.01), reason: '미리보기와 저장이 다르다');
  });

  testWidgets('스티커는 글자 위아래 순서대로, 낙서는 고른 색으로 그려진다', (tester) async {
    final doodle = StickerDef.byId('doodle_heart_fill')!;
    RenderPlan order(int stickerZ) => plan({
      textTool: {
        'layers': [
          const DecorLayer(
            n: 1,
            x: 0.5,
            y: 0.5,
            size: 0.4,
            text: '■',
            style: DecorStyle.box,
            color: '#2233FF',
            z: 5,
          ).toJson(),
        ],
      },
      stickerTool: {
        'layers': [
          DecorLayer(
            n: 1,
            x: 0.5,
            y: 0.5,
            size: 0.9,
            sticker: doodle.id,
            color: '#FF0000',
            z: stickerZ,
          ).toJson(),
        ],
      },
    });
    int red(img.Image o) {
      var n = 0;
      for (final p in o) {
        if (p.r > 230 && p.g < 40 && p.b < 40) n++;
      }
      return n;
    }

    final over = red(await save(tester, flat(), order(9)));
    final under = red(await save(tester, flat(), order(1)));
    expect(over, greaterThan(1000));
    expect(over, greaterThan(under));
  });
}
