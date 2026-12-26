import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beauty_engine/beauty_engine.dart';
import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/fx/face_fx.dart';
import 'package:beautychange/features/camera/fx/face_model.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/camera/fx/fx_glasses.dart';
import 'package:beautychange/features/camera/fx/fx_recipe.dart';
import 'package:beautychange/features/camera/fx/mesh_data.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';
import 'package:beautychange/features/camera/live/mesh_faces.dart';
import 'package:beautychange/features/editor/live/dart_exporter.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import 'support/face_fixture.dart';
import 'support/test_app.dart';

FaceEffectDef fx(String id) => builtInFaceEffects.firstWhere((e) => e.id == id);

typedef Shot = (Uint8List, int, int);

/// [effect] 를 [w]×[h] 투명 그림에 그린 RGBA.
Future<Shot> render(
  FaceFx? effect,
  List<FaceGeometry> faces, {
  int w = 400,
  int h = 400,
  double t = 0,
  Color? on,
}) async {
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  if (on != null) canvas.drawColor(on, BlendMode.src);
  paintFaceFx(canvas, Size(w.toDouble(), h.toDouble()), faces, effect, t: t);
  final im = await rec.endRecording().toImage(w, h);
  final data = (await im.toByteData())!.buffer.asUint8List();
  im.dispose();
  return (data, w, h);
}

FaceFx made(List<Map<String, Object?>> layers, {double amount = 1}) =>
    FaceFx(FxRecipe({'layers': layers}), amount);

/// 사각형 안 그려진(불투명) 점 수.
int inked(Shot r, Rect box) {
  final (px, w, h) = r;
  var n = 0;
  for (var y = math.max(0, box.top.floor()); y < math.min(h, box.bottom.ceil()); y++) {
    for (var x = math.max(0, box.left.floor()); x < math.min(w, box.right.ceil()); x++) {
      if (px[(y * w + x) * 4 + 3] > 30) n++;
    }
  }
  return n;
}

const size = Size(400, 400);
const whole = Rect.fromLTWH(0, 0, 400, 400);

void main() {
  testWidgets('알갱이 칸을 다시 써도 앞에 그린 것이 섞이지 않는다 (같은 것을 다시 그리면 같은 그림)', (tester) async {
    await tester.runAsync(() async {
      final little = faceFxOf(fx('cat_glitter'), glitter: 10);
      final lots = faceFxOf(fx('cat_glitter'), glitter: 100);
      final first = await render(little, [testFace()]);
      final many = await render(lots, [testFace()]);
      final again = await render(little, [testFace()]);
      expect(again.$1, first.$1);
      expect(many.$1, isNot(first.$1));
    });
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  late FacePhoto model;
  final container = ProviderContainer();

  setUpAll(() async {
    await FxLight.load();
    model = await container.read(faceModelProvider.future);
  });
  tearDownAll(container.dispose);

  /// 견본 얼굴의 표면 점 그대로, 살 지도 없이.
  FaceGeometry bare({bool flip = false}) {
    final m = Float32List.fromList(model.face.mesh!);
    if (flip) {
      for (var i = 0; i < m.length; i += 3) {
        m[i] = 1 - m[i];
      }
    }
    return geometryOfMesh(m);
  }

  group('얼굴 맞추기', () {
    test('표면 점이 있으면 그 자리 그대로: 두 눈 사이가 크기 단위, 화면 왼쪽 눈이 eyeL', () {
      final f = MeshFace.of(model.face, size)!;
      expect(f.eyeL.dx, lessThan(f.eyeR.dx));
      expect(f.e, closeTo((f.eyeR - f.eyeL).distance, 1e-6));
      final tip = Offset(model.face.mesh![4 * 3] * 400, model.face.mesh![4 * 3 + 1] * 400);
      expect((f.at(4) - tip).distance, lessThan(0.01));
      expect(f.nz[4], greaterThan(0), reason: '코끝은 카메라를 본다');
    });

    test('좌우로 뒤집힌 그림(거울)에서도 효과 자리는 화면 왼쪽부터 — 왼쪽 눈 번호가 화면 왼쪽', () {
      final f = MeshFace.of(bare(), size)!;
      final m = MeshFace.of(bare(flip: true), size)!;
      expect(m.eyeL.dx, lessThan(m.eyeR.dx));
      expect(m.eyeL.dx, closeTo(400 - f.eyeR.dx, 0.01));
      expect(m.nz[4], greaterThan(0));
    });

    test('표면 점이 없는 폰: 윤곽(눈·코·입·테두리)에 기준 얼굴을 맞춘다 · 눈 이름이 바뀌어 와도 같다 · 기울기를 따른다', () {
      final f = MeshFace.of(testFace(), size)!;
      final s = MeshFace.of(testFace(swapEyes: true), size)!;
      expect(f.e, closeTo(80, 8));
      expect((f.eyeL - s.eyeL).distance, lessThan(0.5));
      expect(f.at(4).dy, greaterThan(f.eyeL.dy));
      expect(f.at(152).dy, greaterThan(f.at(17).dy), reason: '턱은 입술 아래');
      final tilted = MeshFace.of(testFace(tilt: 0.3), size)!;
      expect(tilted.roll, closeTo(0.3, 0.05));
    });

    test('눈 윤곽이 없거나 얼굴이 점만 하면 그리지 않는다', () {
      expect(MeshFace.of(const FaceGeometry(oval: [], leftEye: [], rightEye: []), size), isNull);
      expect(MeshFace.of(testFace(size: 0.02), size), isNull);
    });

    test('머리에 붙는 자리는 얼굴이 기울면 같이 기운다', () {
      final a = MeshFace.of(testFace(), size)!;
      final b = MeshFace.of(testFace(tilt: 0.4), size)!;
      Offset up(MeshFace f) => f.head.project(0, -2, 0) - f.head.project(0, 0, 0);
      expect(up(a).dy, lessThan(0));
      expect(up(b).direction - up(a).direction, closeTo(0.4, 0.05));
    });
  });

  group('흔들림 줄이기', () {
    test('같은 얼굴은 앞 점 쪽으로 섞고, 잠깐 안 보이면 붙잡고 있다가 지운다', () {
      final s = FaceSmoother();
      final a = testFace();
      final b = testFace(cx: 0.52);
      expect(s.push([a], Duration.zero).single, a);
      final mixed = s.push([b], const Duration(milliseconds: 30)).single;
      final x = FaceGeometry.meanOf(mixed.leftEye).dx;
      expect(x, greaterThan(FaceGeometry.meanOf(a.leftEye).dx));
      expect(x, lessThan(FaceGeometry.meanOf(b.leftEye).dx));
      expect(s.push(const [], const Duration(milliseconds: 300)), isNotEmpty, reason: '잠깐은 그대로');
      expect(s.push(const [], const Duration(milliseconds: 600)), isEmpty);
    });

    test('가만히 있는 얼굴의 떨림은 크게 줄이고, 빨리 움직이면 몇 프레임 안에 따라간다 (1€ 필터)', () {
      final s = FaceSmoother();
      final rnd = math.Random(3);
      double eyeX(FaceGeometry f) => FaceGeometry.meanOf(f.leftEye).dx;
      // 15fps 로 2초 동안 ±0.004 떨리는 같은 얼굴.
      var inSpread = 0.0;
      var outSpread = 0.0;
      double? prevIn;
      double? prevOut;
      for (var i = 0; i < 30; i++) {
        final f = testFace(cx: 0.5 + (rnd.nextDouble() - 0.5) * 0.008);
        final o = s.push([f], Duration(milliseconds: i * 66)).single;
        if (i > 5 && prevIn != null && prevOut != null) {
          inSpread += (eyeX(f) - prevIn).abs();
          outSpread += (eyeX(o) - prevOut).abs();
        }
        prevIn = eyeX(f);
        prevOut = eyeX(o);
      }
      expect(outSpread, lessThan(inSpread * 0.3), reason: '떨림 70% 넘게 줄임');
      // 얼굴을 옆으로 빠르게 옮기면(0.1 = 얼굴 폭 1/4) 다섯 프레임 안에 90% 따라간다.
      final start = prevOut!;
      late double now;
      for (var i = 0; i < 5; i++) {
        now = eyeX(s.push([testFace(cx: 0.6)], Duration(milliseconds: (30 + i) * 66)).single);
      }
      expect((now - start) / (0.6 - 0.5), greaterThan(0.9));
    });

    test('멀리 있는 작은 얼굴도 가까운 큰 얼굴과 같은 비율로 따라간다 (얼굴 크기로 속도를 나눔)', () {
      // 얼굴이 초당 얼굴 폭의 30% 씩 천천히 움직일 때, 0.6초 뒤 얼굴 크기 대비 늦은 정도.
      double lag(double size) {
        final s = FaceSmoother();
        late FaceGeometry out;
        late double target;
        for (var i = 0; i <= 9; i++) {
          target = 0.5 + 0.3 * 0.44 * size * i * 0.066;
          out = s.push([testFace(cx: target, size: size)], Duration(milliseconds: i * 66)).single;
        }
        final eye = FaceGeometry.meanOf(out.leftEye).dx;
        return (target - 0.1 * size - eye) / size;
      }

      final big = lag(1);
      final small = lag(0.3);
      expect(big, greaterThan(0));
      expect((small - big).abs(), lessThan(big * 0.2));
    });

    test('1€ 필터: 같은 값이면 그대로, 처음 값은 바로 그 값, 시간이 거꾸로면 들어온 값', () {
      final f = OneEuro();
      expect(f.apply(3, Duration.zero), 3);
      expect(f.apply(3, const Duration(milliseconds: 50)), 3);
      expect(f.apply(5, const Duration(milliseconds: 40)), 5);
    });

    test('멀리 떨어진 얼굴은 섞지 않는다 (다른 사람)', () {
      final s = FaceSmoother()..push([testFace(cx: 0.25)], Duration.zero);
      final far = testFace(cx: 0.75);
      expect(s.push([far], const Duration(milliseconds: 30)).single, far);
    });

    test('표면 점도 같이 걸러지고, 살 지도는 새 것을 쓴다', () {
      final s = FaceSmoother()..push([bare()], Duration.zero);
      final moved = Float32List.fromList(model.face.mesh!);
      for (var i = 0; i < moved.length; i += 3) {
        moved[i] += 0.004;
      }
      final next = geometryOfMesh(moved, patch: model.face.patch);
      final out = s.push([next], const Duration(milliseconds: 33)).single;
      expect(out.mesh![0], greaterThan(model.face.mesh![0]));
      expect(out.mesh![0], lessThan(moved[0]));
      expect(identical(out.patch, model.face.patch), isTrue);
    });
  });

  group('효과 전부', () {
    test('모든 얼굴 효과에 그릴 값이 있다 · 값 없는 효과는 그리지 않는다', () {
      for (final e in builtInFaceEffects) {
        expect(faceFxOf(e)?.recipe.isEmpty, isFalse, reason: e.id);
      }
      expect(builtInFaceEffects.length, greaterThanOrEqualTo(40));
    });

    testWidgets('기울인 얼굴·작은 얼굴·두 명·거울·표면 점 없는 폰에서도 다 그려지고, 얼굴이 없으면 아무것도 안 그린다', (tester) async {
      final cases = {
        '견본': [model.face],
        '거울': [bare(flip: true)],
        '점 없는 폰': [testFace()],
        '기울기': [testFace(tilt: 0.5)],
        '작은 얼굴': [testFace(size: 0.35)],
        '두 명': [testFace(cx: 0.28, size: 0.5), testFace(cx: 0.72, size: 0.5)],
      };
      await tester.runAsync(() async {
        for (final e in builtInFaceEffects) {
          final f = faceFxOf(e);
          expect(inked(await render(f, const []), whole), 0, reason: e.id);
          for (final MapEntry(:key, :value) in cases.entries) {
            expect(
              inked(await render(f, value, t: 0.5), whole),
              greaterThan(5),
              reason: '${e.id} · $key',
            );
          }
        }
      });
    });

    testWidgets('효과마다 다른 그림 (같은 얼굴)', (tester) async {
      final shots = <Uint8List>[];
      await tester.runAsync(() async {
        for (final e in builtInFaceEffects) {
          shots.add((await render(faceFxOf(e), [model.face])).$1);
        }
      });
      for (var i = 0; i < shots.length; i++) {
        for (var j = i + 1; j < shots.length; j++) {
          var diff = 0;
          for (var k = 0; k < shots[i].length; k += 4) {
            var d = 0;
            for (var c = 0; c < 4; c++) {
              d = math.max(d, (shots[i][k + c] - shots[j][k + c]).abs());
            }
            if (d > 30) diff++;
          }
          expect(
            diff,
            greaterThan(40),
            reason: '${builtInFaceEffects[i].id} vs ${builtInFaceEffects[j].id}',
          );
        }
      }
    });

    testWidgets('반짝이는 시각에 따라 밝기가 바뀌고, 같은 시각이면 똑같고, 되풀이하는 끝은 처음과 같다', (tester) async {
      for (final id in ['silver_dew', 'hologram', 'heart_rain', 'snow_night', 'butterflies']) {
        final f = faceFxOf(fx(id));
        final (a, b, again, end) = (await tester.runAsync(
          () async => (
            await render(f, [model.face]),
            await render(f, [model.face], t: 0.37),
            await render(f, [model.face]),
            await render(f, [model.face], t: faceFxTurns.toDouble()),
          ),
        ))!;
        expect(a.$1, again.$1, reason: '$id: 프레임마다 흔들리지 않게');
        expect(a.$1, isNot(b.$1), reason: id);
        var off = 0;
        for (var i = 3; i < a.$1.length; i += 4) {
          if ((a.$1[i] - end.$1[i]).abs() > 24) off++;
        }
        expect(off, lessThan(20), reason: '$id: 되풀이할 때 튀지 않게');
      }
    });
  });

  group('반짝이 양', () {
    test('70 이 만든 모습 그대로 · 0 이면 반짝이가 사라지되 반짝이만으로 된 효과는 조금 남는다', () {
      expect(faceFxOf(fx('panda_glitter'), glitter: 70)!.amount, 1);
      expect(faceFxOf(fx('panda_glitter'), glitter: 0)!.amount, 0);
      expect(faceFxOf(fx('panda_glitter'), glitter: 100)!.amount, greaterThan(1));
      final only = builtInFaceEffects.firstWhere((e) => faceFxOf(e)!.recipe.onlyGrains);
      expect(faceFxOf(only, glitter: 0)!.amount, greaterThan(0));
    });

    test('조절 막대가 없는 효과(안경)는 양을 바꿔도 그대로', () {
      expect(faceFxOf(fx('geek'), glitter: 10)!.amount, 1);
    });

    testWidgets('많이 하면 더 많이 칠해지고, 적게 하면 덜', (tester) async {
      final n = (await tester.runAsync(
        () async => [
          for (final g in [20, 70, 100])
            inked(await render(faceFxOf(fx('silver_dew'), glitter: g), [model.face]), whole),
        ],
      ))!;
      expect(n[0], lessThan(n[1] * 0.6));
      expect(n[2], greaterThan(n[1]));
    });
  });

  group('살 위에만', () {
    testWidgets('머리카락·손이 덮은 자리엔 글리터가 안 떠 있는다', (tester) async {
      final m = model.face.mesh!;
      // 얼굴 오른쪽 볼만 검은 머리가 덮은 것처럼.
      final nose = m[4 * 3];
      final cover = FacePatch.of(m, (x, y) => x > nose + 0.05 ? (38, 26, 28) : (232, 196, 180));
      final f = faceFxOf(fx('silver_dew'));
      final (free, hid) = (await tester.runAsync(
        () async => (
          await render(f, [geometryOfMesh(m)]),
          await render(f, [geometryOfMesh(m, patch: cover)]),
        ),
      ))!;
      final right = Rect.fromLTRB((nose + 0.09) * 400, 0, 400, 400);
      final left = Rect.fromLTRB(0, 0, nose * 400, 400);
      expect(inked(free, right), greaterThan(80));
      expect(inked(hid, right), lessThan(inked(free, right) * 0.08));
      expect(inked(hid, left), greaterThan(inked(free, left) * 0.6), reason: '안 덮인 쪽은 그대로');
    });
  });

  test('방이 어두우면 붙인 것도 같이 어두워진다 (밝은 얼굴에서는 만든 색 그대로)', () {
    FaceGeometry under(int light) {
      final m = model.face.mesh!;
      return FaceGeometry(
        oval: model.face.oval,
        leftEye: model.face.leftEye,
        rightEye: model.face.rightEye,
        mouth: model.face.mouth,
        upperLip: model.face.upperLip,
        mesh: m,
        patch: FacePatch.of(m, (x, y) => (light, light * 4 ~/ 5, light * 3 ~/ 4)),
      );
    }

    const size = Size.square(400);
    final day = MeshFace.of(under(235), size)!;
    final room = MeshFace.of(under(120), size)!;
    final night = MeshFace.of(under(45), size)!;
    expect((day.lit, day.shade), (1.0, null));
    expect(room.lit, inInclusiveRange(0.6, 0.85));
    expect(night.lit, inInclusiveRange(0.35, 0.6));
    expect(night.shade, isNotNull);
  });

  group('안경', () {
    testWidgets('두 눈 위에 걸리고, 기울이면 같이 기울고, 작은 얼굴엔 작게', (tester) async {
      final f = faceFxOf(fx('geek'));
      final (a, b, c) = (await tester.runAsync(
        () async => (
          await render(f, [testFace()]),
          await render(f, [testFace(tilt: 0.35)]),
          await render(f, [testFace(size: 0.4)]),
        ),
      ))!;
      final p = MeshFace.of(testFace(), size)!;
      final mid = (p.eyeL + p.eyeR) / 2;
      final band = Rect.fromCenter(center: mid, width: 3 * p.e, height: 1.4 * p.e);
      expect(inked(a, band), greaterThan(inked(a, whole) * 0.8));
      final low = Rect.fromCenter(
        center: p.eyeR + Offset(0.2 * p.e, 0.75 * p.e),
        width: 0.5 * p.e,
        height: 0.2 * p.e,
      );
      expect(inked(b, low), greaterThan(inked(a, low) + 20), reason: '기울이면 오른쪽 알이 내려온다');
      expect(inked(c, whole), lessThan(inked(a, whole) * 0.35));
    });

    testWidgets('투명 뿔테(clear): 같은 자리에 훨씬 옅게, 그래도 사라지지는 않는다', (tester) async {
      Map<String, Object?> g(double clear) => {
        'glasses': {'kind': 'acetate', 'body': '#000000', 'bodyEnv': 0, 'tintA': 0, 'clear': clear},
      };
      // 흰 바탕을 얼마나 어둡게 덮었나.
      Future<int> dark(double clear) async {
        final (px, _, _) = await render(made([g(clear)]), [testFace()], on: Colors.white);
        var n = 0;
        for (var i = 0; i < px.length; i += 4) {
          n += 255 - px[i];
        }
        return n;
      }

      final (solid, clear) = (await tester.runAsync(() async => (await dark(0), await dark(0.9))))!;
      expect(clear, lessThan(solid * 0.6));
      expect(clear, greaterThan(solid * 0.05));
    });
  });

  group('이상한 값 (나중에 사람이 만든 효과도 같은 길로 읽는다)', () {
    testWidgets('모르는 재료·글자·빈 그림·터무니없는 수가 와도 멈추지 않고, 아는 것만 그린다', (tester) async {
      final odd = [
        made([
          {'firework': 3, 'scatter': 'many'},
        ]),
        made([
          {
            'scatter': {'per': 1e12, 'size': 'big', 'where': 7, 'cols': <Object?>[]},
          },
          {
            'gems': {'points': 'x', 'size': -4},
          },
          {
            'tint': {'x': null, 'size': 0, 'color': 5},
          },
          {
            'art': {'path': 'M L Q zz 3', 'on': 'nowhere', 'size': 0},
          },
          {
            'glasses': {'shape': 9, 'w': 'wide'},
          },
        ]),
        made([
          {
            'scatter': {
              'per': -5,
              'where': [
                {
                  'line': [999, -3, 'a'],
                },
              ],
            },
          },
          {
            'art': {'path': 'M0 0 L1 0 L1 1 Z', 'fill': 'notacolor', 'x': 1e9, 'on': 'skin'},
          },
        ]),
        FaceFx(FxRecipe(const {}), 1),
      ];
      final watch = Stopwatch()..start();
      await tester.runAsync(() async {
        for (final f in odd) {
          await render(f, [model.face]);
          await render(f, [testFace()], t: 0.5);
        }
      });
      expect(watch.elapsed, lessThan(const Duration(seconds: 20)), reason: '큰 수로 폰을 멈추지 못한다');
      expect(odd.first.recipe.isEmpty, isTrue);
    });
  });

  test('얼굴 그물 자료: 삼각형이 있는 점만 가리키고, 좌우 짝은 두 번 바꾸면 제자리', () {
    expect(meshTriangles.every((i) => i >= 0 && i < MeshFace.count), isTrue);
    expect(meshCanon, hasLength(MeshFace.count * 3));
    expect(meshUv, hasLength(MeshFace.count * 2));
    for (var i = 0; i < MeshFace.count; i++) {
      expect(meshMate[meshMate[i]], i);
    }
    expect(meshMate[33], 263);
  });

  testWidgets('효과 판: 글리터 묶음이 있고, 칸마다 실제 효과 그림이 그려진다', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [faceModelProvider.overrideWith((_) => model)],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showFaceEffectSheet(
                context,
                catalog: FaceEffectCatalog(builtInFaceEffectGroups, builtInFaceEffects),
                selected: null,
                wearsGlasses: false,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.faceEffectGroupGlitter));
    await tester.pumpAndSettle();
    for (final e in builtInFaceEffects.where((e) => e.group == 'glitter').take(6)) {
      final tile = find.byKey(ValueKey('faceFx.${e.id}'));
      expect(tile, findsOneWidget, reason: e.id);
      expect(find.descendant(of: tile, matching: find.byType(CustomPaint)), findsWidgets);
    }
    expect(
      find.byKey(const ValueKey('faceFx.cat_glitter')),
      findsNothing,
      reason: '다른 묶음 효과는 안 보임',
    );
  });

  testWidgets('저장기는 효과 다음에 얼굴 효과를 결과 그림 위에 그린다', (tester) async {
    final dir = Directory.systemTemp.createTempSync('bc_fx');
    addTearDown(() => dir.deleteSync(recursive: true));
    final src = '${dir.path}/src.png';
    File(src).writeAsBytesSync(
      img.encodePng(img.Image(width: 200, height: 100)..clear(img.ColorRgb8(10, 10, 10))),
    );
    final out = '${dir.path}/out.png';
    await tester.runAsync(
      () => DartExporter().export(
        ExportRequest(
          sourcePath: src,
          plan: RenderPlan.build(EditStack.empty),
          outPath: out,
          format: ImageFormat.png,
        ),
        overlay: (canvas, size) {
          expect(size, const Size(200, 100));
          canvas.drawRect(
            const Rect.fromLTWH(150, 0, 50, 100),
            Paint()..color = const Color(0xFFFF0000),
          );
        },
      ),
    );
    final im = img.decodePng(File(out).readAsBytesSync())!;
    expect(im.getPixel(175, 50).r, 255);
    expect(im.getPixel(20, 50).r, lessThan(40));
  });
}
