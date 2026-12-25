import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/core/l10n/labels.g.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_math.dart';
import 'package:beautychange/features/editor/live/live_photo.dart';
import 'package:beautychange/features/projects/project.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

/// 화장 단계 (ADR 0035): 얼굴 점으로 부위만 물들이고, 미리보기·저장이 같은 그림.
class _Faces implements FaceLocator {
  new(this.faces);

  final List<FaceGeometry> faces;

  @override
  Future<List<FaceGeometry>> locate(ui.Image upright) async => faces;
}

RenderPlan _plan(List<(String, Map<String, Object?>)> ops) {
  var stack = EditStack.empty;
  for (final (i, (type, params)) in ops.indexed) {
    stack = stack.apply(
      EditOp(id: 'o$i', type: type, params: params, createdAt: DateTime(2026, 12, 24)),
    );
  }
  return RenderPlan.build(stack);
}

// 피부색 바탕 + 입술 자리만 붉은 사진 (testFace 기준 입술: x 0.45~0.55, y 0.62~0.66).
const _skin = (205, 170, 150);
const _lipPx = (190, 115, 115);

bool _inLip(double x, double y) => x > 0.455 && x < 0.545 && y > 0.625 && y < 0.655;

String _photo(
  Directory dir, {
  bool lips = true,
  String name = 'face.png',
  bool Function(double x, double y)? lipAt,
}) {
  final im = img.Image(width: 256, height: 256);
  final at = lipAt ?? _inLip;
  for (final p in im) {
    final (r, g, b) = lips && at(p.x / 256, p.y / 256) ? _lipPx : _skin;
    p
      ..r = r
      ..g = g
      ..b = b;
  }
  final path = '${dir.path}/$name';
  File(path).writeAsBytesSync(img.encodePng(im));
  return path;
}

Uint8List _rgba(String path) {
  final im = img.decodePng(File(path).readAsBytesSync())!;
  return im.convert(numChannels: 4).getBytes(order: img.ChannelOrder.rgba);
}

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('live_makeup'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<img.Image> export(
    WidgetTester tester,
    String path,
    RenderPlan p,
    List<FaceGeometry> faces,
  ) async {
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter(faces: FaceStore(_Faces(faces)))
          .export(ExportRequest(sourcePath: path, plan: p, outPath: out, format: ImageFormat.png)),
    );
    return img.decodePng(File(out).readAsBytesSync())!;
  }

  final cherry = _plan([
    ('makeup.lip', {'color': '#B0233F', 'finish': 'matte', 'amount': 100}),
  ]);

  group('계획에서 화장 값 읽기', () {
    test('색·세기·마감을 읽고, 세기 0·모르는 색은 그리지 않는다', () {
      final m = makeupOf(
        _plan([
          ('makeup.lip', {'color': '#C8506A', 'finish': 'glossy', 'amount': 50}),
          ('makeup.brow', {'color': '#4A3A32', 'amount': 0}),
        ]),
      );
      expect(m.lip, const MakeupPart(Color(0xFFC8506A), 0.5));
      expect(m.lipFinish, LipFinish.glossy);
      expect(m.blush, isNull, reason: '안 쓴 부위');
      expect(parseHexColor('pink'), isNull, reason: '"#RRGGBB" 가 아니면 그 부위는 건너뛴다');
      expect(parseHexColor('#c8506a'), const Color(0xFFC8506A));
      expect(m.brow, isNull, reason: '세기 0');
      expect(m.isEmpty, isFalse);
      expect(makeupOf(_plan([])).isEmpty, isTrue);
      expect(LiveRecipe.from(cherry).makeup.lip?.color, const Color(0xFFB0233F));
    });

    test('화장 도구 5개는 실시간 렌더러가 그리는 도구다', () {
      for (final id in makeupTools) {
        expect(liveTools, contains(id));
      }
    });
  });

  test('휘기 앞 방향은 결과→원본 휘기의 역이다 (눈 키우기 위에서도 렌즈가 따라간다)', () {
    final face = testFace();
    const size = Size(256, 256);
    final ws = orderedWarps(
      faceWarps(face, const Reshape({'face.shape.slim': 0.8, 'face.eyes.size': 1}), size),
    );
    expect(ws, isNotEmpty);
    var moved = 0;
    for (final p in [...face.leftEye, ...face.rightEye, face.leftEyeCenter, ...face.oval.take(8)]) {
      final src = Offset(p.dx * 256, p.dy * 256);
      final out = warpForward(src, ws);
      expect((warpSource(out, ws) - src).distance, lessThan(0.05));
      if ((out - src).distance > 0.5) moved++;
    }
    expect(moved, greaterThan(4), reason: '실제로 움직이는 점이 있어야 의미가 있다');
  });

  group('저장', () {
    testWidgets('립은 입술 자리만 물들이고, 이마·볼·배경은 그대로', (tester) async {
      final path = _photo(dir);
      final o = await export(tester, path, cherry, [testFace()]);
      final lip = o.getPixel(128, 163);
      expect(lip.r - lip.g, greaterThan(_lipPx.$1 - _lipPx.$2 + 15), reason: '고른 체리색 쪽으로 더 붉어진다');
      for (final (x, y) in [(128, 80), (90, 140), (20, 20), (128, 200)]) {
        final px = o.getPixel(x, y);
        expect((px.r.toInt(), px.g.toInt(), px.b.toInt()), _skin, reason: '($x, $y)');
      }
    });

    testWidgets('입술이 가려진 사진(입술 자리가 볼과 같은 색 = 손)엔 립을 그리지 않는다', (tester) async {
      final path = _photo(dir, lips: false);
      final o = await export(tester, path, cherry, [testFace()]);
      final lip = o.getPixel(128, 163);
      expect((lip.r.toInt(), lip.g.toInt(), lip.b.toInt()), _skin);
    });

    test('가렸다고 표시된 얼굴엔 립을 그리지 않는다 (그리는 함수)', () async {
      final face = testFace();
      Future<int> redAtLip(FaceGeometry f) async {
        final rec = ui.PictureRecorder();
        final c = Canvas(rec)..drawColor(const Color(0xFFCDAA96), BlendMode.src);
        paintMakeup(
          c,
          const Size(256, 256),
          makeupOf(cherry),
          [f],
          baseW: 256,
          baseH: 256,
          toOut: (x, y) => Offset(x * 256, y * 256),
        );
        final im = await rec.endRecording().toImage(256, 256);
        final px = (await im.toByteData())!;
        const i = (163 * 256 + 128) * 4;
        return px.getUint8(i) - px.getUint8(i + 1);
      }

      expect(await redAtLip(face), greaterThan(0xCD - 0xAA + 15));
      expect(await redAtLip(face.withLipsCovered(true)), 0xCD - 0xAA);
    });

    testWidgets('입을 벌리면 입 속(안쪽 두 선 사이)은 칠하지 않는다', (tester) async {
      // 입술 띠(0.60~0.70) 전체가 붉은 사진 — 입 속 자리가 그대로 남는지 본다.
      final path = _photo(dir, lipAt: (x, y) => x > 0.43 && x < 0.57 && y > 0.6 && y < 0.7);
      final base = testFace();
      final open = FaceGeometry(
        oval: base.oval,
        leftEye: base.leftEye,
        rightEye: base.rightEye,
        leftCheek: base.leftCheek,
        rightCheek: base.rightCheek,
        upperLip: const [Offset(0.42, 0.60), Offset(0.5, 0.595), Offset(0.58, 0.60)],
        mouth: const [Offset(0.42, 0.70), Offset(0.5, 0.705), Offset(0.58, 0.70)],
        innerUpperLip: const [Offset(0.44, 0.625), Offset(0.5, 0.625), Offset(0.56, 0.625)],
        innerLowerLip: const [Offset(0.44, 0.675), Offset(0.5, 0.675), Offset(0.56, 0.675)],
      );
      final o = await export(tester, path, cherry, [open]);
      final teeth = o.getPixel(128, 166);
      expect((teeth.r.toInt(), teeth.g.toInt()), (_lipPx.$1, _lipPx.$2), reason: '입 속은 원래 색 그대로');
      final upper = o.getPixel(128, 156);
      expect(upper.r - upper.g, greaterThan(_lipPx.$1 - _lipPx.$2 + 10), reason: '윗입술은 칠한다');
    });

    testWidgets('얼굴을 못 찾은 사진은 화장 값이 있어도 그대로', (tester) async {
      final path = _photo(dir);
      final o = await export(tester, path, cherry, const []);
      final lip = o.getPixel(128, 163);
      expect((lip.r.toInt(), lip.g.toInt(), lip.b.toInt()), _lipPx);
    });

    testWidgets('블러셔·섀도·눈썹·렌즈도 그 자리만 바꾼다', (tester) async {
      final path = _photo(dir, lips: false);
      final o = await export(
        tester,
        path,
        _plan([
          ('makeup.blush', {'color': '#E0507A', 'amount': 100}),
          ('makeup.brow', {'color': '#3A2A22', 'amount': 100}),
          ('makeup.eyeshadow', {'color': '#8A4A38', 'amount': 100}),
        ]),
        [testFace()],
      );
      int diff(int x, int y) {
        final p = o.getPixel(x, y);
        return (p.r - _skin.$1).abs().toInt() +
            (p.g - _skin.$2).abs().toInt() +
            (p.b - _skin.$3).abs().toInt();
      }

      // testFace: 볼 (0.37, 0.55)·(0.63, 0.55), 눈썹 y≈0.385, 눈 y 0.45.
      expect(diff(95, 140), greaterThan(8), reason: '왼볼');
      expect(diff(161, 140), greaterThan(8), reason: '오른볼');
      expect(diff(102, 99), greaterThan(8), reason: '왼눈썹');
      expect(diff(128, 230), 0, reason: '턱 아래');
      expect(diff(10, 128), 0, reason: '배경');
    });
  });

  testWidgets('미리보기와 저장이 같은 그림이다', (tester) async {
    final path = _photo(dir);
    final faces = [testFace()];
    final plan = _plan([
      ('makeup.lip', {'color': '#C8506A', 'finish': 'glossy', 'amount': 80}),
      ('makeup.blush', {'color': '#F08C8C', 'amount': 60}),
    ]);
    final key = GlobalKey();
    late ui.Image shot;
    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 256,
                height: 256,
                child: LivePhoto(sourcePath: path, plan: plan, luts: LutCache(), faces: faces),
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 10; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await tester.pump();
      }
      final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      shot = await boundary.toImage();
    });
    final bytes = (await tester.runAsync(() => shot.toByteData()))!.buffer.asUint8List();
    final saved = await export(tester, path, plan, faces);
    var painted = 0;
    for (final (x, y) in [(128, 163), (120, 162), (95, 140), (161, 140), (128, 80), (20, 20)]) {
      final i = (y * shot.width + x) * 4;
      final s = saved.getPixel(x, y);
      expect((bytes[i] - s.r).abs(), lessThanOrEqualTo(3), reason: '($x, $y) r');
      expect((bytes[i + 1] - s.g).abs(), lessThanOrEqualTo(3), reason: '($x, $y) g');
      if ((s.g - _skin.$2).abs() > 4 && (s.g - _lipPx.$2).abs() > 4) painted++;
    }
    expect(painted, greaterThan(1), reason: '화장이 실제로 들어간 자리를 비교해야 한다');
  });

  group('입술 가림 판정', () {
    test('붉은 입술이 보이면 가리지 않은 것, 입술 자리가 볼과 같은 색이면 가린 것', () {
      final face = testFace();
      expect(lipsCoveredIn(_rgba(_photo(dir)), 256, 256, face), isFalse);
      expect(
        lipsCoveredIn(_rgba(_photo(dir, lips: false, name: 'hand.png')), 256, 256, face),
        isTrue,
      );
    });

    testWidgets('얼굴을 찾을 때 한 번 재서 기억한다', (tester) async {
      final store = FaceStore(_Faces([testFace()]));
      final path = _photo(dir, lips: false);
      final found = (await tester.runAsync(() => store.facesFor(path)))!;
      expect(found.single.lipsCovered, isTrue);
    });
  });

  group('얼굴 부위 보정 (눈 밑·치아·컨투어)', () {
    // 입을 벌리고 웃는 얼굴: 입술 띠 0.60~0.70, 안쪽(이) 0.625~0.675.
    FaceGeometry smile() {
      final base = testFace();
      return FaceGeometry(
        oval: base.oval,
        leftEye: base.leftEye,
        rightEye: base.rightEye,
        leftCheek: base.leftCheek,
        rightCheek: base.rightCheek,
        upperLip: const [Offset(0.42, 0.60), Offset(0.5, 0.595), Offset(0.58, 0.60)],
        mouth: const [Offset(0.42, 0.70), Offset(0.5, 0.705), Offset(0.58, 0.70)],
        innerUpperLip: const [Offset(0.44, 0.625), Offset(0.5, 0.625), Offset(0.56, 0.625)],
        innerLowerLip: const [Offset(0.44, 0.675), Offset(0.5, 0.675), Offset(0.56, 0.675)],
      );
    }

    const yellowTeeth = (226, 214, 170);
    String smilePhoto({bool teeth = true}) {
      final im = img.Image(width: 256, height: 256);
      for (final p in im) {
        final x = p.x / 256;
        final y = p.y / 256;
        final inMouth = x > 0.43 && x < 0.57 && y > 0.6 && y < 0.7;
        final inTeeth = x > 0.45 && x < 0.55 && y > 0.63 && y < 0.67;
        final (r, g, b) = inTeeth
            ? (teeth ? yellowTeeth : (60, 30, 35))
            : (inMouth ? _lipPx : _skin);
        p
          ..r = r
          ..g = g
          ..b = b;
      }
      final path = '${dir.path}/smile_$teeth.png';
      File(path).writeAsBytesSync(img.encodePng(im));
      return path;
    }

    test('계획에서 눈 밑·치아·컨투어 값을 읽는다', () {
      final m = makeupOf(
        _plan([
          ('skin.darkcircle', {'amount': 40}),
          ('skin.teeth', {'amount': 80}),
          ('makeup.contour', {'shade': 30, 'highlight': 50}),
        ]),
      );
      expect((m.darkCircle, m.teeth, m.contourShade, m.contourHighlight), (0.4, 0.8, 0.3, 0.5));
      expect(m.isEmpty, isFalse);
    });

    test('이가 보이면 이 자리만 찾고, 입 속이 어둡거나 입을 다물면 없다', () {
      final f = smile();
      final mask = teethMaskIn(_rgba(smilePhoto()), 256, 256, f);
      expect(mask, isNotNull);
      expect(
        teethMaskIn(_rgba(smilePhoto(teeth: false)), 256, 256, f),
        isNull,
        reason: '입 속 어둠은 이가 아니다',
      );
      expect(teethMaskIn(_rgba(_photo(dir)), 256, 256, testFace()), isNull, reason: '다문 입');
    });

    testWidgets('치아 미백은 이만 덜 누렇게 밝히고 입술·피부는 그대로', (tester) async {
      final path = smilePhoto();
      final o = await export(
        tester,
        path,
        _plan([
          ('skin.teeth', {'amount': 100}),
        ]),
        [smile()],
      );
      final t = o.getPixel(128, 166);
      final yellow0 = (yellowTeeth.$1 + yellowTeeth.$2) / 2 - yellowTeeth.$3;
      final yellow1 = (t.r + t.g) / 2 - t.b;
      expect(yellow1, lessThan(yellow0 * 0.5), reason: '노란 기가 반 넘게 빠진다');
      final lip = o.getPixel(128, 156);
      expect((lip.r.toInt(), lip.g.toInt(), lip.b.toInt()), _lipPx, reason: '입술');
      final skin = o.getPixel(128, 80);
      expect((skin.r.toInt(), skin.g.toInt(), skin.b.toInt()), _skin);
    });

    testWidgets('애교살: 눈 바로 밑은 도톰하게 밝고 그 아래 경계는 옅게 어둡다, 나머지는 그대로', (tester) async {
      final path = _photo(dir, lips: false);
      final o = await export(
        tester,
        path,
        _plan([
          ('face.eyes.aegyo', {'amount': 100}),
        ]),
        [testFace()],
      );
      num lum(int x, int y) {
        final p = o.getPixel(x, y);
        return (p.r + p.g + p.b) / 3;
      }

      final skin = (_skin.$1 + _skin.$2 + _skin.$3) / 3;
      // testFace 눈: 가운데 (0.4, 0.45), 반지름 0.035×0.012 → 아래 눈꺼풀 y ≈ 118.
      for (final x in [102, 154]) {
        expect(
          [for (var y = 118; y <= 122; y++) lum(x, y)].reduce(math.max),
          greaterThan(skin + 3),
        );
        expect([for (var y = 120; y <= 126; y++) lum(x, y)].reduce(math.min), lessThan(skin - 2));
      }
      for (final (x, y) in [(128, 150), (102, 140), (60, 118), (128, 118)]) {
        expect(lum(x, y), closeTo(skin, 1), reason: '($x, $y) 는 그대로');
      }
    });

    testWidgets('눈 밑만 밝아지고, 컨투어는 볼 아래를 어둡게·콧대를 밝게 한다', (tester) async {
      final path = _photo(dir, lips: false);
      final o = await export(
        tester,
        path,
        _plan([
          ('skin.darkcircle', {'amount': 100}),
          ('makeup.contour', {'shade': 100, 'highlight': 100}),
        ]),
        [testFace()],
      );
      int lum(int x, int y) {
        final p = o.getPixel(x, y);
        return (p.r + p.g + p.b).toInt();
      }

      const skinLum = 205 + 170 + 150;
      // testFace: 눈 (0.4, 0.45)·(0.6, 0.45), 두 눈 사이 0.2.
      expect(lum(102, 124), greaterThan(skinLum + 4), reason: '왼눈 밑');
      expect(lum(128, 30), skinLum, reason: '이마 위는 그대로');
      expect(lum(10, 128), skinLum, reason: '배경');
    });
  });

  group('아이라인·속눈썹·글리터·룩', () {
    test('룩은 고른 묶음 × 세기이고, 부위를 따로 고치면 그 부위만 덮어쓴다', () {
      final look = makeupOf(
        _plan([
          ('makeup.look', {'look': 'glam', 'amount': 50}),
          ('makeup.lip', {'color': '#F08C9A', 'finish': 'matte', 'amount': 40}),
        ]),
      );
      final glam = makeupLooks['glam']!;
      expect(look.lip, const MakeupPart(Color(0xFFF08C9A), 0.4), reason: '직접 고친 립이 이긴다');
      expect(look.shadow!.amount, closeTo(glam.shadow!.amount * 0.5, 1e-9));
      expect(look.eyeliner, MakeupStyle('wing', glam.eyeliner!.amount * 0.5));
      expect(
        makeupOf(
          _plan([
            ('makeup.look', {'look': 'daily', 'amount': 0}),
          ]),
        ).isEmpty,
        isTrue,
      );
    });

    test('룩 선택지(tools.yaml)마다 묶음이 있다', () {
      final p = ToolRegistry.builtIn['makeup.look']!.params.firstWhere((p) => p.name == 'look');
      expect(p.values.toSet(), makeupLooks.keys.toSet());
    });

    testWidgets('아이라인·속눈썹은 눈 위만, 글리터는 고른 부위만 바꾼다', (tester) async {
      final path = _photo(dir, lips: false);
      int diffAt(img.Image o, int x, int y) {
        final p = o.getPixel(x, y);
        return (p.r - _skin.$1).abs().toInt() +
            (p.g - _skin.$2).abs().toInt() +
            (p.b - _skin.$3).abs().toInt();
      }

      int changedIn(img.Image o, Rect r) {
        var n = 0;
        for (var y = r.top.toInt(); y < r.bottom; y++) {
          for (var x = r.left.toInt(); x < r.right; x++) {
            if (diffAt(o, x, y) > 6) n++;
          }
        }
        return n;
      }

      // testFace 눈: 가운데 (0.4, 0.45)·(0.6, 0.45), 폭 ±0.035, 높이 ±0.012 → 위 눈꺼풀 y≈0.438 (112px).
      const eyes = Rect.fromLTRB(85, 95, 171, 118);
      const chin = Rect.fromLTRB(100, 190, 156, 215);
      final liner = await export(
        tester,
        path,
        _plan([
          ('makeup.eyeliner', {'style': 'wing', 'amount': 100}),
          ('makeup.lashes', {'style': 'volume', 'amount': 100}),
        ]),
        [testFace()],
      );
      expect(changedIn(liner, eyes), greaterThan(40));
      expect(changedIn(liner, chin), 0);
      final lineOnly = await export(
        tester,
        path,
        _plan([
          ('makeup.eyeliner', {'style': 'wing', 'amount': 100}),
        ]),
        [testFace()],
      );
      expect(changedIn(lineOnly, eyes), greaterThan(15), reason: '아이라인만으로도 눈 위가 바뀐다');
      final glitter = await export(
        tester,
        path,
        _plan([
          ('makeup.glitter', {'area': 'cheek', 'color': '#F5F5F5', 'amount': 100, 'size': 60}),
        ]),
        [testFace()],
      );
      expect(
        changedIn(glitter, const Rect.fromLTRB(80, 120, 176, 160)),
        greaterThan(10),
        reason: '볼',
      );
      expect(changedIn(glitter, const Rect.fromLTRB(100, 20, 156, 60)), 0, reason: '이마');
    });

    test('눈 윤곽 점이 적으면 아이라인을 그리지 않는다 (엉뚱한 꺾임 방지)', () async {
      final base = testFace();
      final thin = FaceGeometry(
        oval: base.oval,
        leftEye: base.leftEye.take(5).toList(),
        rightEye: base.rightEye.take(5).toList(),
      );
      final rec = ui.PictureRecorder();
      final c = Canvas(rec)..drawColor(const Color(0xFFCDAA96), BlendMode.src);
      paintMakeup(
        c,
        const Size(256, 256),
        const MakeupRecipe(eyeliner: MakeupStyle('wing', 1)),
        [thin],
        baseW: 256,
        baseH: 256,
        toOut: (x, y) => Offset(x * 256, y * 256),
      );
      final im = await rec.endRecording().toImage(256, 256);
      final px = (await im.toByteData())!.buffer.asUint8List();
      var changed = 0;
      for (var i = 0; i < px.length; i += 4) {
        if (px[i] != 0xCD || px[i + 1] != 0xAA) changed++;
      }
      expect(changed, 0);
    });
  });

  group('편집기 메이크업 묶음 (엔진 없는 빌드)', () {
    final t = DateTime(2026, 12, 24);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.makeup);
    List<Project> projects() => [
      Project(
        id: 'p1',
        sourcePath: _photo(dir),
        stack: EditStack.empty,
        createdAt: t,
        updatedAt: t,
      ),
    ];

    // 얼굴 찾기는 실제 파일을 풀어서 → 진짜 시간과 화면 시간을 번갈아.
    Future<void> settleFaces(WidgetTester tester, TestApp app) async {
      for (var i = 0; i < 40; i++) {
        if (app.container.read(editorControllerProvider(args)).faces != null) return;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      fail('얼굴 찾기가 끝나지 않았다');
    }

    testWidgets('얼굴을 찾은 사진: 립을 골라 색 동그라미를 누르고 완료하면 그 색이 저장된다', (tester) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces([testFace()]),
        projects: projects(),
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
      );
      await settleFaces(tester, app);
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(
        c.toolsIn(ToolCategory.makeup).map((t) => t.id).toSet(),
        makeupTools.where((id) => id.startsWith('makeup.')).toSet(),
      );

      await tester.tap(find.text(toolLabel(en, 'makeup.lip')).first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('editor.swatches')), findsOneWidget);
      final lip = ToolRegistry.builtIn['makeup.lip']!.params.firstWhere((p) => p.name == 'color');
      expect(find.byKey(ValueKey('editor.swatch.${lip.values.first}')), findsOneWidget);
      // 색 동그라미도 누르는 칸 48dp (CLAUDE.md 5장).
      final box = tester.getSize(find.byKey(ValueKey('editor.swatch.${lip.values.first}')));
      expect(box.shortestSide, greaterThanOrEqualTo(48));
      // 좁은 폰에선 색 줄이 옆으로 밀린다 — 끝 색까지 밀어서 누른다.
      await tester.ensureVisible(find.byKey(const ValueKey('editor.swatch.#B0233F')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor.swatch.#B0233F')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
      await tester.pumpAndSettle();
      final saved = (await app.repo.find('p1'))!.stack.active;
      expect(saved.single.type, 'makeup.lip');
      expect(saved.single.params['color'], '#B0233F');
      expect(tester.takeException(), isNull);
    });

    testWidgets('입을 다문 사진엔 치아 미백이 없고, 눈 밑 그늘은 있다', (tester) async {
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces([testFace()]),
        projects: projects(),
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
      );
      await settleFaces(tester, app);
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      final beauty = c.toolsIn(ToolCategory.beauty).map((t) => t.id);
      expect(beauty, contains('skin.darkcircle'));
      expect(beauty, isNot(contains('skin.teeth')));
      expect(c.toolsIn(ToolCategory.makeup).map((t) => t.id), contains('makeup.contour'));
    });

    testWidgets('얼굴을 못 찾으면 메이크업 묶음을 숨기고 한 번 알린다', (tester) async {
      final app = TestApp(fullEngine: false, faceLocator: _Faces(const []), projects: projects());
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.makeup),
      );
      await settleFaces(tester, app);
      await tester.pump();
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.categories, isNot(contains(ToolCategory.makeup)));
      expect(find.text(en.editorNoFaceToast), findsOneWidget);
    });
  });
}
