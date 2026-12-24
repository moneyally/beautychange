import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/app/router.dart';
import 'package:beautychange/features/editor/editor_controller.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_locator.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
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

/// 잡티 지우기 (skin.blemish.auto · manual, ADR 0035 보탬 2): 붉은 잡티만 찾고, 둘레 피부로 덮고,
/// 미리보기·저장 모두 원본 단계에서 지운다.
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

const _size = 512;
const _skin = (205, 170, 150);

// testFace 기준 자리 (0~1): 왼볼 붉은 잡티 · 오른볼 갈색 점 · 오른볼 아래 붉은 선 · 왼눈 바로 옆 붉은 잡티 · 오른쪽 턱 옅은 주근깨.
const _acne = Offset(0.37, 0.58);
const _mole = Offset(0.63, 0.56);
const _eyeSpot = Offset(0.40, 0.452);
const _freckle = Offset(0.58, 0.66);

/// 피부색 바탕에 표시들을 얹은 사진의 픽셀 (RGBA).
Uint8List _pixels({
  bool acne = true,
  bool mole = true,
  bool line = true,
  bool eyeSpot = true,
  bool freckle = true,
}) {
  final px = Uint8List(_size * _size * 4);
  for (var y = 0; y < _size; y++) {
    for (var x = 0; x < _size; x++) {
      final u = x / _size;
      final v = y / _size;
      var (r, g, b) = (_skin.$1.toDouble(), _skin.$2.toDouble(), _skin.$3.toDouble());
      void blend((int, int, int) c, double a) {
        r += (c.$1 - r) * a;
        g += (c.$2 - g) * a;
        b += (c.$3 - b) * a;
      }

      double soft(Offset c, double rad) {
        final d = (Offset(u, v) - c).distance / rad;
        return d >= 1 ? 0 : 1 - d * d;
      }

      if (acne) blend((215, 130, 128), soft(_acne, 0.013));
      if (eyeSpot) blend((215, 130, 128), soft(_eyeSpot, 0.01));
      if (mole) blend((88, 62, 48), soft(_mole, 0.009));
      // 옅은 갈색 — 아주 진하지 않아서 '고르게 어두워졌다(갈색)'로만 가려낼 수 있다.
      if (freckle) blend((172, 134, 112), soft(_freckle, 0.011));
      if (line && v > 0.6 && v < 0.604 && u > 0.58 && u < 0.68) blend((215, 130, 128), 1);
      final i = (y * _size + x) * 4;
      px[i] = r.round();
      px[i + 1] = g.round();
      px[i + 2] = b.round();
      px[i + 3] = 255;
    }
  }
  return px;
}

String _write(Directory dir, Uint8List px, {String name = 'face.png'}) {
  final im = img.Image.fromBytes(width: _size, height: _size, bytes: px.buffer, numChannels: 4);
  final path = '${dir.path}/$name';
  File(path).writeAsBytesSync(img.encodePng(im));
  return path;
}

bool _near(Blemish b, Offset p) => (Offset(b.x, b.y) - p).distance < 0.02;

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('live_heal'));
  tearDown(() => dir.deleteSync(recursive: true));

  group('잡티 찾기', () {
    test('붉은 잡티는 찾고, 갈색 점·가는 선·눈가는 남긴다', () {
      final found = blemishesIn(_pixels(), _size, _size, testFace());
      expect(found.where((b) => _near(b, _acne)), hasLength(1), reason: '볼의 붉은 잡티');
      final acne = found.firstWhere((b) => _near(b, _acne));
      expect(acne.score, greaterThanOrEqualTo(blemishThreshold(0.6)), reason: '기본 세기에서 지운다');
      expect(acne.r, inInclusiveRange(0.008, 0.04), reason: '번진 가장자리까지 덮는 크기');
      expect(acne.dirs, isNonZero, reason: '덮을 피부를 가져올 방향을 골라 둔다');
      expect(found.where((b) => _near(b, _mole)), isEmpty, reason: '점(애교점)은 얼굴 특징 — 남긴다');
      expect(found.where((b) => _near(b, _freckle)), isEmpty, reason: '주근깨도 얼굴 특징 — 남긴다');
      expect(
        found.where((b) => b.x > 0.58 && b.x < 0.68 && (b.y - 0.602).abs() < 0.02),
        isEmpty,
        reason: '가는 선(머리카락·주름)은 잡티가 아니다',
      );
      expect(found.where((b) => _near(b, _eyeSpot)), isEmpty, reason: '눈 둘레는 건드리지 않는다');
    });

    test('둘레에 가져올 맨 피부가 없으면(좁은 피부 사이) 지우지 않고 남긴다 — 지우면 얼룩', () {
      // 잡티 둘레 16픽셀까지만 피부, 그 밖은 파란 물건(손에 든 것·배경)으로 덮은 사진.
      final px = _pixels(mole: false, line: false, eyeSpot: false, freckle: false);
      final c = _acne * _size.toDouble();
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          final d = (Offset(x.toDouble(), y.toDouble()) - c).distance;
          if (d < 16 || d > 40) continue;
          final i = (y * _size + x) * 4;
          px[i] = 40;
          px[i + 1] = 60;
          px[i + 2] = 140;
        }
      }
      expect(blemishesIn(px, _size, _size, testFace()).where((b) => _near(b, _acne)), isEmpty);
    });

    test('깨끗한 피부·얼굴이 너무 작은 사진에선 아무것도 고르지 않는다', () {
      final clean = _pixels(acne: false, mole: false, line: false, eyeSpot: false, freckle: false);
      expect(blemishesIn(clean, _size, _size, testFace()), isEmpty);
      expect(blemishesIn(_pixels(), _size, _size, testFace(size: 0.2)), isEmpty);
    });

    test('얼굴 찾기(FaceStore)가 잡티 자리를 붙여 둔다', () async {
      final path = _write(dir, _pixels());
      final faces = await FaceStore(_Faces([testFace()])).facesFor(path);
      expect(faces.single.blemishes.where((b) => _near(b, _acne)), hasLength(1));
    });
  });

  group('계획에서 잡티 값 읽기', () {
    test('자동 세기를 올리면 옅은 잡티까지, 붓 자리는 op 마다 쌓이고 틀린 자리는 버린다', () {
      final face = testFace().withMarks(
        blemishes: const [Blemish(0.3, 0.5, 0.01, 0.2), Blemish(0.4, 0.5, 0.01, 0.05)],
      );
      expect(const Heal(auto: 0.2).spotsFor([face]), hasLength(1), reason: '약하게 = 또렷한 것만');
      expect(const Heal(auto: 1).spotsFor([face]), hasLength(2));
      expect(Heal.none.spotsFor([face]), isEmpty);

      final h = healOf(
        _plan([
          ('skin.blemish.auto', {'amount': 60}),
          (
            'skin.blemish.manual',
            {
              'spots': [
                [0.2, 0.3],
                [1.4, 0.3],
                'x',
                [0.5],
              ],
              'radius': 20,
            },
          ),
          (
            'skin.blemish.manual',
            {
              'spots': [
                [0.6, 0.7],
              ],
              'radius': 8,
            },
          ),
        ]),
      );
      expect(h.auto, 0.6);
      expect(h.manual, [(x: 0.2, y: 0.3, r: 0.02, dirs: 0), (x: 0.6, y: 0.7, r: 0.008, dirs: 0)]);
      expect(
        LiveRecipe.from(
          _plan([
            ('skin.blemish.auto', {'amount': 30}),
          ]),
        ).heal.auto,
        0.3,
      );
      expect(liveTools, containsAll(['skin.blemish.auto', 'skin.blemish.manual']));
      expect(healSpotValue(0.123456, 2), [0.1235, 1.0]);
    });
  });

  group('지우기', () {
    Future<Uint8List> healed(Uint8List px, List<HealSpot> spots) async {
      final buf = await ui.ImmutableBuffer.fromUint8List(px);
      final desc = ui.ImageDescriptor.raw(
        buf,
        width: _size,
        height: _size,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final frame = await (await desc.instantiateCodec()).getNextFrame();
      final out = await healImage(frame.image, RestoreJob(spots: spots));
      return (await out.toByteData())!.buffer.asUint8List();
    }

    int lumAt(Uint8List px, Offset p) {
      final i = ((p.dy * _size).round() * _size + (p.dx * _size).round()) * 4;
      return (px[i] * 2126 + px[i + 1] * 7152 + px[i + 2] * 722) ~/ 10000;
    }

    testWidgets('잡티 자리는 둘레 피부색이 되고, 원 밖(상자 모서리)은 그대로다', (tester) async {
      // 가로로 밝기가 바뀌는 바탕 + 오른쪽 한 방향에서만 가져오기 — 상자 모서리까지 옆 피부를 옮기면 네모 자국으로 드러난다.
      final px = Uint8List(_size * _size * 4);
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          final i = (y * _size + x) * 4;
          final t = x / _size;
          final d = (Offset(x.toDouble(), y.toDouble()) - const Offset(256, 256)).distance;
          final spot = d < 6 ? 1.0 : 0.0;
          px[i] = (150 + 80 * t + 20 * spot).round();
          px[i + 1] = (120 + 80 * t - 50 * spot).round();
          px[i + 2] = (100 + 80 * t - 40 * spot).round();
          px[i + 3] = 255;
        }
      }
      const spot = (x: 0.5, y: 0.5, r: 0.02, dirs: 1);
      final out = (await tester.runAsync(() => healed(px, [spot])))!;
      const c = Offset(0.5, 0.5);
      expect(
        (lumAt(out, c) - lumAt(px, const Offset(0.5, 0.53))).abs(),
        lessThan(6),
        reason: '가운데가 둘레 피부 밝기로',
      );
      // 상자(반지름 10.24 픽셀) 안, 원 밖 (가운데에서 12.7 픽셀).
      const corner = Offset(0.5 + 9 / _size, 0.5 + 9 / _size);
      for (final ch in [0, 1, 2]) {
        final i = ((corner.dy * _size).round() * _size + (corner.dx * _size).round()) * 4 + ch;
        expect(out[i], px[i], reason: '원 밖은 건드리지 않는다 (채널 $ch)');
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('저장: 잡티 자동을 걸면 지운 사진, 안 걸면 그대로 (미리보기와 같은 원본 단계)', (tester) async {
      final path = _write(dir, _pixels(mole: false, line: false, eyeSpot: false, freckle: false));
      Future<img.Image> export(RenderPlan p) async {
        final out = '${dir.path}/out.png';
        await tester.runAsync(
          () => DartExporter(
            faces: FaceStore(_Faces([testFace()])),
          ).export(ExportRequest(sourcePath: path, plan: p, outPath: out, format: ImageFormat.png)),
        );
        return img.decodePng(File(out).readAsBytesSync())!;
      }

      int green(img.Image im) =>
          im.getPixel((_acne.dx * _size).round(), (_acne.dy * _size).round()).g.toInt();
      final plain = await export(_plan([]));
      final fixed = await export(
        _plan([
          ('skin.blemish.auto', {'amount': 60}),
        ]),
      );
      expect(green(plain), lessThan(_skin.$2 - 25), reason: '잡티 그대로');
      expect((green(fixed) - _skin.$2).abs(), lessThan(10), reason: '둘레 피부색으로 지움');
      // 붓 자리도 같은 길로 지운다.
      final brushed = await export(
        _plan([
          (
            'skin.blemish.manual',
            {
              'spots': [healSpotValue(_acne.dx, _acne.dy)],
              'radius': 24,
            },
          ),
        ]),
      );
      expect((green(brushed) - _skin.$2).abs(), lessThan(10));
    });
  });

  testWidgets('미리보기도 원본 단계에서 지운다 (저장과 같은 그림)', (tester) async {
    final path = _write(dir, _pixels(mole: false, line: false, eyeSpot: false, freckle: false));
    final faces = (await tester.runAsync(() => FaceStore(_Faces([testFace()])).facesFor(path)))!;
    final plan = _plan([
      ('skin.blemish.auto', {'amount': 60}),
      ('filter.lut', {'filter': 'portrait_cloud', 'amount': 70}),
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
    int g(Offset p) => bytes[((p.dy * 256).round() * shot.width + (p.dx * 256).round()) * 4 + 1];
    // 필터 위에서도 (필터 그림도 같은 자리를 지운다) 잡티 자리 = 옆 맨 피부.
    expect(
      (g(_acne) - g(_acne + const Offset(0, 0.05))).abs(),
      lessThan(10),
      reason: '미리보기에서도 잡티 자리가 둘레 피부색',
    );
    expect(tester.takeException(), isNull);
  });

  group('주름 완화', () {
    // 피부 바탕 + 눈 밑 가는 선 · 이마 가는 선 · 진한 눈.
    Uint8List lined() {
      final px = _pixels(acne: false, mole: false, line: false, eyeSpot: false, freckle: false);
      void put(int x, int y, (int, int, int) c) {
        final i = (y * _size + x) * 4;
        px[i] = c.$1;
        px[i + 1] = c.$2;
        px[i + 2] = c.$3;
      }

      for (var x = (0.37 * _size).round(); x < (0.43 * _size).round(); x++) {
        for (var y = 0; y < 2; y++) {
          put(x, (0.49 * _size).round() + y, (150, 110, 95));
          put(x + 20, (0.33 * _size).round() + y, (150, 110, 95));
        }
      }
      for (var y = 0; y < _size; y++) {
        for (var x = 0; x < _size; x++) {
          final d = Offset((x / _size - 0.4) / 0.035, (y / _size - 0.45) / 0.012).distance;
          if (d < 1) put(x, y, (40, 30, 30));
        }
      }
      return px;
    }

    Future<Uint8List> run(Uint8List px, RestoreJob job) async {
      final buf = await ui.ImmutableBuffer.fromUint8List(px);
      final desc = ui.ImageDescriptor.raw(
        buf,
        width: _size,
        height: _size,
        pixelFormat: ui.PixelFormat.rgba8888,
      );
      final frame = await (await desc.instantiateCodec()).getNextFrame();
      final out = await healImage(frame.image, job);
      return (await out.toByteData())!.buffer.asUint8List();
    }

    int g(Uint8List px, double u, double v) =>
        px[((v * _size).round() * _size + (u * _size).round()) * 4 + 1];

    testWidgets('눈 밑 주름 선은 흐려지고, 눈과 이마(앞머리가 덮는 곳)는 그대로다', (tester) async {
      final px = lined();
      final out = (await tester.runAsync(
        () => run(px, RestoreJob(wrinkles: [(face: testFace(), amount: 1)])),
      ))!;
      final before = _skin.$2 - g(px, 0.4, 0.49);
      final after = _skin.$2 - g(out, 0.4, 0.49);
      expect(after, lessThan(before * 0.5), reason: '선과 피부의 차이가 반 이하로');
      expect(g(out, 0.4, 0.45), closeTo(g(px, 0.4, 0.45), 3), reason: '눈동자는 그대로');
      // 눈 아래 가장자리(눈 밑 자리와 붙은 곳)도 번지지 않는다 — 속눈썹 선이 흐려지면 눈이 흐리멍덩해 보인다.
      for (final v in [0.458, 0.46]) {
        expect(g(out, 0.4, v), closeTo(g(px, 0.4, v), 6), reason: '눈 아래 가장자리 $v');
      }
      expect(g(out, 0.42, 0.33), g(px, 0.42, 0.33), reason: '이마는 건드리지 않는다');
      expect(g(out, 0.3, 0.75), g(px, 0.3, 0.75), reason: '자리 밖 피부는 그대로');
    });

    test('계획에서 읽고, 세기 0 이면 할 일이 없다', () {
      final h = healOf(
        _plan([
          ('skin.wrinkle', {'amount': 40}),
        ]),
      );
      expect(h.wrinkle, 0.4);
      expect(h.isEmpty, isFalse);
      final faces = [testFace()];
      expect(h.jobFor(faces).isEmpty, isFalse);
      expect(Heal.none.jobFor(faces).isEmpty, isTrue);
      expect(const Heal(wrinkle: 0.5).jobFor(const []).isEmpty, isTrue, reason: '얼굴이 없으면 할 일 없음');
      expect(liveTools, contains('skin.wrinkle'));
    });

    testWidgets('저장에도 주름 완화가 들어간다', (tester) async {
      final path = _write(dir, lined());
      final out = '${dir.path}/out.png';
      await tester.runAsync(
        () => DartExporter(faces: FaceStore(_Faces([testFace()]))).export(
          ExportRequest(
            sourcePath: path,
            plan: _plan([
              ('skin.wrinkle', {'amount': 100}),
            ]),
            outPath: out,
            format: ImageFormat.png,
          ),
        ),
      );
      final im = img.decodePng(File(out).readAsBytesSync())!;
      final lineG = im.getPixel((0.4 * _size).round(), (0.49 * _size).round()).g.toInt();
      expect(_skin.$2 - lineG, lessThan((_skin.$2 - 110) * 0.5));
    });
  });

  group('원탭 보정', () {
    test('세기 하나로 매끈·밝기·광·선명하게·잡티·눈 밑·치아를 같이, 부위를 따로 고치면 그 값', () {
      final all = LiveRecipe.from(
        _plan([
          ('beauty.auto', {'amount': 100}),
        ]),
      );
      expect(all.skin.smooth, beautyAuto.smooth);
      expect(all.skin.brightness, beautyAuto.brightness);
      expect(all.skin.shine, beautyAuto.shine);
      expect(all.skin.detail, beautyAuto.detail);
      expect(all.heal.auto, beautyAuto.blemish);
      expect(all.makeup.darkCircle, beautyAuto.darkCircle);
      expect(all.makeup.teeth, beautyAuto.teeth);
      final half = LiveRecipe.from(
        _plan([
          ('beauty.auto', {'amount': 50}),
        ]),
      );
      expect(half.skin.smooth, beautyAuto.smooth * 0.5);
      // 부위 도구가 이긴다 — 잡티(①)는 단계 순서상 원탭(⑤)보다 먼저 읽혀도 마찬가지.
      final mixed = LiveRecipe.from(
        _plan([
          ('beauty.auto', {'amount': 100}),
          ('skin.smooth', {'amount': 20, 'texture': 35}),
          ('skin.blemish.auto', {'amount': 10}),
          ('skin.darkcircle', {'amount': 0}),
        ]),
      );
      expect(mixed.skin.smooth, 0.2);
      expect(mixed.skin.brightness, beautyAuto.brightness, reason: '안 고친 값은 원탭 그대로');
      expect(mixed.heal.auto, 0.1);
      expect(mixed.makeup.darkCircle, 0);
      expect(liveTools, contains('beauty.auto'));
    });
  });

  group('편집기 (엔진 없는 빌드)', () {
    final t = DateTime(2026, 12, 24);
    const args = EditorArgs(projectId: 'p1', category: ToolCategory.beauty);

    Future<EditorController> open(WidgetTester tester, Uint8List px) async {
      final path = _write(dir, px);
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces([testFace()]),
        projects: [
          Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.beauty),
      );
      for (var i = 0; i < 40; i++) {
        if (app.container.read(editorControllerProvider(args)).faces != null) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      return c;
    }

    testWidgets('잡티를 찾은 사진에만 잡티 자동이 보인다', (tester) async {
      final c = await open(tester, _pixels());
      expect(c.hasBlemishes, isTrue);
      expect(c.toolsIn(ToolCategory.beauty).map((t) => t.id), contains('skin.blemish.auto'));
      expect(c.toolsIn(ToolCategory.beauty).first.id, 'beauty.auto', reason: '원탭 보정이 맨 앞');
      expect(tester.takeException(), isNull);
    });

    testWidgets('잡티 붓: 사진을 누른 자리가 적히고, 되돌리기로 빼고, 완료하면 op 하나로 저장된다', (tester) async {
      final c = await open(
        tester,
        _pixels(mole: false, line: false, eyeSpot: false, freckle: false),
      );
      final tool = ToolRegistry.builtIn['skin.blemish.manual']!;
      expect(c.toolsIn(ToolCategory.beauty), contains(tool), reason: '붓은 얼굴 없이도 쓸 수 있다');
      c.openTool(tool);
      await tester.pumpAndSettle();
      expect(find.text(en.blemishTapHint), findsOneWidget);
      // 사진을 풀 때까지 (진짜 시간).
      for (
        var i = 0;
        i < 40 && find.byKey(const ValueKey('editor.live.tap')).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      final area = tester.getRect(find.byKey(const ValueKey('editor.live.tap')));
      Future<void> tapAt(Offset p) async {
        await tester.tapAt(area.topLeft + Offset(p.dx * area.width, p.dy * area.height));
        await tester.pump(const Duration(milliseconds: 400));
      }

      await tapAt(_acne);
      await tapAt(const Offset(0.6, 0.6));
      expect(find.text(en.blemishSpotCount(2)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('editor.spots.undo')));
      await tester.pumpAndSettle();
      final spots = c.state.draft!.params['spots']! as List;
      expect(spots, hasLength(1));
      final s = spots.single as List;
      expect((s[0] as double) - _acne.dx, closeTo(0, 0.01), reason: '누른 자리 = 원본 자리');
      expect((s[1] as double) - _acne.dy, closeTo(0, 0.01));
      await tester.tap(find.byKey(const ValueKey('editor.tool.done')));
      await tester.pumpAndSettle();
      final ops = c.state.stack.active.where((o) => o.type == 'skin.blemish.manual').toList();
      expect(ops, hasLength(1));
      // 다시 열면 빈 값에서 — 같은 자리를 두 번 넣지 않는다.
      c.openTool(tool);
      await tester.pumpAndSettle();
      expect(c.state.draft!.params['spots'], anyOf(isNull, isEmpty));
      expect(tester.takeException(), isNull);
    });

    testWidgets('네이티브 엔진 빌드엔 붓이 없다 (누를 미리보기가 아직 없다)', (tester) async {
      final path = _write(dir, _pixels());
      final app = TestApp(
        faceLocator: _Faces([testFace()]),
        projects: [
          Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.beauty),
      );
      await tester.pumpAndSettle();
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.liveOnly, isFalse);
      expect(
        c.toolsIn(ToolCategory.beauty).map((t) => t.id),
        isNot(contains('skin.blemish.manual')),
      );
    });

    testWidgets('얼굴을 못 찾은 사진엔 주름 완화가 없다', (tester) async {
      final path = _write(dir, _pixels());
      final app = TestApp(
        fullEngine: false,
        faceLocator: _Faces(const []),
        projects: [
          Project(id: 'p1', sourcePath: path, stack: EditStack.empty, createdAt: t, updatedAt: t),
        ],
      );
      await app.pump(
        tester,
        location: Routes.editorWith(project: 'p1', category: ToolCategory.beauty),
      );
      for (var i = 0; i < 40; i++) {
        if (app.container.read(editorControllerProvider(args)).faces != null) break;
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      final c = app.container.read(editorControllerProvider(args).notifier);
      expect(c.toolsIn(ToolCategory.beauty).map((t) => t.id), isNot(contains('skin.wrinkle')));
      expect(c.toolsIn(ToolCategory.beauty).map((t) => t.id), isNot(contains('beauty.auto')));
      expect(c.toolsIn(ToolCategory.beauty).map((t) => t.id), contains('skin.detail'));
    });

    testWidgets('깨끗한 사진엔 잡티 자동을 숨긴다 (움직여도 바뀌는 게 없는 막대)', (tester) async {
      final c = await open(
        tester,
        _pixels(acne: false, mole: false, line: false, eyeSpot: false, freckle: false),
      );
      expect(c.hasBlemishes, isFalse);
      expect(c.toolsIn(ToolCategory.beauty).map((t) => t.id), isNot(contains('skin.blemish.auto')));
    });
  });

  test('누른 자리 → 원본 자리는 돌리기·뒤집기·자르기의 거꾸로다', () {
    const out = Size(300, 400);
    for (final r in [
      const LiveRecipe(),
      const LiveRecipe(angle: 90, flipH: true),
      const LiveRecipe(angle: 17, cropRect: {'x': 0.1, 'y': 0.2, 'w': 0.6, 'h': 0.5}),
      const LiveRecipe(angle: 270, flipV: true, cropAspect: 'r4_5'),
    ]) {
      for (final p in const [Offset(0.3, 0.4), Offset(0.62, 0.51)]) {
        final o = r.baseToOut(640, 480, out, p.dx, p.dy);
        final back = r.outToBase(640, 480, out, o);
        expect((back - p).distance, lessThan(1e-6), reason: '${r.angle}° $p');
      }
    }
  });

  test('얼굴형으로 휜 사진에서도 누른 자리가 원본 잡티 자리로 간다', () {
    final face = testFace();
    const r = LiveRecipe(reshape: (slim: 0.8, small: 0.4, chin: 0, vline: 0, width: 0, eyes: 0));
    const size = Size(512, 512);
    final warps = orderedWarps(faceWarps(face, r.reshape, size));
    // 원본 잡티 자리가 휜 그림에서 간 곳을 눌렀다고 치면, 다시 원본 자리가 나와야 한다.
    final shown = warpForward(_acne * 512, warps);
    final back = tapToBase(r, [face], 512, 512, size, shown);
    expect((back - _acne).distance, lessThan(0.002));
    expect((shown / 512 - _acne).distance, greaterThan(0.005), reason: '휘기가 실제로 자리를 옮겼다');
  });

  test('기울기 빼기: 한쪽이 밝은 둘레도 고르게 본다 (빛 받은 얼굴)', () {
    // 빛이 비스듬히 든 피부: 왼쪽 → 오른쪽 밝기 차가 잡티 판단을 막지 않는다.
    final px = _pixels(mole: false, line: false, eyeSpot: false, freckle: false);
    for (var y = 0; y < _size; y++) {
      for (var x = 0; x < _size; x++) {
        final i = (y * _size + x) * 4;
        final k = 0.85 + 0.3 * x / _size;
        for (var ch = 0; ch < 3; ch++) {
          px[i + ch] = math.min(255, (px[i + ch] * k).round());
        }
      }
    }
    final found = blemishesIn(px, _size, _size, testFace());
    expect(found.where((b) => _near(b, _acne)), hasLength(1));
  });
}
