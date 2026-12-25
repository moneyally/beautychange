// 얼굴 효과 2차 (2026-12-24, 오너 '글리터 모음·안경 많이·판다'): 판다 눈 무늬, 안경 모양 12가지·큐빅·진주 줄,
// 글리터 자리(눈두덩·입술·콧등·떨어짐)·모양(하트·별)·오로라 색. 여러 상황(기울기·작은 얼굴·두 명·옆얼굴·점 모자람)도.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/face_effect_sheet.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_paint.dart';
import 'package:beautychange/features/camera/face_fx/face_fx_recipes.dart';
import 'package:beautychange/features/camera/face_fx/face_model.dart';
import 'package:beautychange/features/camera/face_fx/face_pose.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/l10n/gen/app_localizations.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'face_fx_test.dart' show inked, render;
import 'support/face_fixture.dart';
import 'support/test_app.dart';

FaceEffectDef fx(String id) => builtInFaceEffects.firstWhere((e) => e.id == id);

const whole = Rect.fromLTWH(0, 0, 400, 400);

/// 사각형 안 그려진 점들의 평균 색 (r, g, b) — 투명한 점은 뺀다.
(double, double, double) meanColor((Uint8List, int, int) r, Rect box) {
  final (px, w, _) = r;
  var n = 0;
  var (sr, sg, sb) = (0.0, 0.0, 0.0);
  for (var y = box.top.floor(); y < box.bottom.ceil(); y++) {
    for (var x = box.left.floor(); x < box.right.ceil(); x++) {
      final i = (y * w + x) * 4;
      if (px[i + 3] < 30) continue;
      n++;
      sr += px[i];
      sg += px[i + 1];
      sb += px[i + 2];
    }
  }
  return n == 0 ? (0, 0, 0) : (sr / n, sg / n, sb / n);
}

/// 사각형 안 어두운(검은 테) 점 수 — 흰 반사줄은 빼고 센다.
int darkInked((Uint8List, int, int) r, Rect box) {
  final (px, w, h) = r;
  var n = 0;
  for (var y = math.max(0, box.top.floor()); y < math.min(h, box.bottom.ceil()); y++) {
    for (var x = math.max(0, box.left.floor()); x < math.min(w, box.right.ceil()); x++) {
      final i = (y * w + x) * 4;
      if (px[i + 3] > 30 && px[i] < 90) n++;
    }
  }
  return n;
}

void main() {
  final face = testFace();
  final p = FacePose.of(face, const Size(400, 400))!;

  group('판다', () {
    testWidgets('눈 둘레는 진하고 눈 자리(가운데)는 비워 두어 눈이 보인다', (tester) async {
      final parts = [const EyePatches(Color(0xFF26262B))];
      final out = (await tester.runAsync(() => render(parts, [face])))!;
      final eye = Rect.fromCenter(center: p.eyeL, width: 10, height: 6);
      final ring = Rect.fromCenter(
        center: p.eyeL + Offset(-0.2 * p.s, 0.16 * p.s),
        width: 10,
        height: 8,
      );
      expect(inked(out, eye), lessThan(inked(out, ring) * 0.5), reason: '눈 자리는 거의 비었다');
      expect(inked(out, ring), greaterThan(40), reason: '둘레는 진하다');
      // 무늬는 눈보다 바깥 아래로 처진다: 바깥 아래가 안쪽 위보다 많이 칠해진다.
      final outerLow = Rect.fromCenter(
        center: p.eyeL + Offset(-0.3 * p.s, 0.18 * p.s),
        width: 14,
        height: 10,
      );
      final innerHigh = Rect.fromCenter(
        center: p.eyeL + Offset(0.3 * p.s, -0.18 * p.s),
        width: 14,
        height: 10,
      );
      expect(inked(out, outerLow), greaterThan(inked(out, innerHigh)));
    });

    test('판다 효과에는 눈 무늬가 들어 있다', () {
      for (final id in ['panda', 'panda_glitter']) {
        expect(facePartsOf(fx(id)).whereType<EyePatches>(), hasLength(1), reason: id);
      }
    });
  });

  group('안경', () {
    testWidgets('캣아이·나비·에비에이터는 바깥(귀) 쪽 모양이 좌우 거울로 같다', (tester) async {
      for (final shape in [LensShape.catEye, LensShape.butterfly, LensShape.aviator]) {
        final out = (await tester.runAsync(
          () => render([Glasses(shape, const Color(0xFF000000))], [face]),
        ))!;
        // 왼쪽 렌즈 바깥 위와 오른쪽 렌즈 바깥 위가 같은 양 (거울). 반사줄은 일부러 같은 쪽이라 테만 센다.
        final l = Rect.fromLTWH(p.eyeL.dx - 0.55 * p.s, p.mid.dy - 0.4 * p.s, 0.3 * p.s, 0.3 * p.s);
        final r = Rect.fromLTWH(p.eyeR.dx + 0.25 * p.s, p.mid.dy - 0.4 * p.s, 0.3 * p.s, 0.3 * p.s);
        final (a, b) = (darkInked(out, l), darkInked(out, r));
        expect((a - b).abs(), lessThan(math.max(12, (a + b) * 0.06)), reason: '$shape $a $b');
      }
    });

    testWidgets('캣아이는 바깥 위로 올라간다 — 안쪽 위보다 바깥 위에 테가 많다', (tester) async {
      final out = (await tester.runAsync(
        () => render([const Glasses(LensShape.catEye, Color(0xFF000000))], [face]),
      ))!;
      final outer = Rect.fromLTWH(
        p.eyeR.dx + 0.3 * p.s,
        p.mid.dy - 0.36 * p.s,
        0.2 * p.s,
        0.2 * p.s,
      );
      final inner = Rect.fromLTWH(
        p.eyeR.dx - 0.5 * p.s,
        p.mid.dy - 0.36 * p.s,
        0.2 * p.s,
        0.2 * p.s,
      );
      expect(inked(out, outer), greaterThan(inked(out, inner)));
    });

    testWidgets('고글은 한 장 — 두 눈 사이 코 위도 렌즈로 덮인다 (보통 안경은 비어 있다)', (tester) async {
      final mid = Rect.fromCenter(center: p.mid + Offset(0, 0.05 * p.s), width: 6, height: 6);
      final shield = (await tester.runAsync(
        () => render(
          [const Glasses(LensShape.shield, Color(0xFF000000), tint: Color(0x80000000))],
          [face],
        ),
      ))!;
      final round = (await tester.runAsync(
        () => render(
          [const Glasses(LensShape.round, Color(0xFF000000), tint: Color(0x80000000))],
          [face],
        ),
      ))!;
      expect(inked(shield, mid), greaterThan(20));
      expect(inked(round, mid), 0);
      // 한 장이라 색도 한 겹 (두 장이 겹치면 더 진해진다).
      final (px, w, _) = shield;
      final c = p.mid + Offset(0, 0.05 * p.s);
      expect(px[(c.dy.round() * w + c.dx.round()) * 4 + 3], lessThan(115));
    });

    testWidgets('진주 줄은 다리 끝에서 얼굴 아래로 늘어지고, 큐빅은 테를 따라 박힌다', (tester) async {
      final chain = (await tester.runAsync(
        () => render(
          [const Glasses(LensShape.round, Color(0xFF000000), chain: Color(0xFFF3EEE8))],
          [face],
        ),
      ))!;
      final plain = (await tester.runAsync(
        () => render([const Glasses(LensShape.round, Color(0xFF000000))], [face]),
      ))!;
      final below = Rect.fromLTRB(0, p.mid.dy + 0.6 * p.s, 400, 400);
      expect(inked(chain, below), greaterThan(150));
      expect(inked(plain, below), 0);

      final crystal = (await tester.runAsync(
        () => render(
          [const Glasses(LensShape.soft, Color(0x00000000), rhinestones: Color(0xFFDCE6FF))],
          [face],
        ),
      ))!;
      // 테는 투명이라 그려진 건 전부 큐빅: 렌즈 둘레에만 있고 렌즈 가운데는 비었다.
      expect(inked(crystal, whole), greaterThan(200));
      expect(inked(crystal, Rect.fromCenter(center: p.eyeL, width: 10, height: 10)), 0);
    });
  });

  group('글리터 자리', () {
    Future<(Uint8List, int, int)> glitter(
      WidgetTester tester,
      GlitterRegion r, {
      FaceGeometry? on,
    }) async => (await tester.runAsync(
      () => render(
        [
          Glitter(1, r, const [Color(0xFFFFFFFF)]),
        ],
        [on ?? face],
      ),
    ))!;

    testWidgets('눈두덩 가루는 눈 위(눈썹 아래)에만', (tester) async {
      final out = await glitter(tester, GlitterRegion.eyelids);
      final total = inked(out, whole);
      final band = Rect.fromLTRB(
        p.eyeL.dx - 0.4 * p.s,
        p.mid.dy - 0.3 * p.s,
        p.eyeR.dx + 0.4 * p.s,
        p.mid.dy,
      );
      expect(total, greaterThan(50));
      expect(inked(out, band), greaterThan(total * 0.85));
      expect(inked(out, Rect.fromLTRB(0, p.mid.dy + 0.2 * p.s, 400, 400)), 0, reason: '눈 아래엔 없음');
    });

    testWidgets('입술 가루는 입술 테두리 밖으로 나가지 않는다 · 입술 점이 없으면 안 그린다', (tester) async {
      final out = await glitter(tester, GlitterRegion.lips);
      final lips = Path()..addPolygon(p.lips, true);
      final b = lips.getBounds().inflate(2);
      expect(inked(out, whole), greaterThan(10));
      expect(inked(out, b), inked(out, whole), reason: '전부 입술 상자 안');
      final noLips = FaceGeometry(oval: face.oval, leftEye: face.leftEye, rightEye: face.rightEye);
      expect(inked(await glitter(tester, GlitterRegion.lips, on: noLips), whole), 0);
    });

    testWidgets('콧등 가루는 두 눈 아래 띠에 모인다', (tester) async {
      final out = await glitter(tester, GlitterRegion.noseBridge);
      final total = inked(out, whole);
      final band = Rect.fromLTRB(
        p.eyeL.dx - 0.6 * p.s,
        p.mid.dy,
        p.eyeR.dx + 0.6 * p.s,
        p.noseTip.dy + 0.1 * p.s,
      );
      expect(inked(out, band), greaterThan(total * 0.9));
    });

    testWidgets('떨어지는 가루는 시각에 따라 움직이고, 한 바퀴(0→1) 끝은 처음과 같다 (끊김 없이 되풀이)', (tester) async {
      Future<(Uint8List, int, int)> at(double t) async => (await tester.runAsync(
        () => render(
          const [
            Glitter(1, GlitterRegion.falling, [Color(0xFFFFFFFF)], bit: GlitterBit.heart),
          ],
          [face],
          t: t,
        ),
      ))!;
      final a = await at(0);
      final b = await at(0.4);
      final end = await at(1);
      expect(a.$1, isNot(b.$1));
      var diff = 0;
      for (var i = 3; i < a.$1.length; i += 4) {
        if ((a.$1[i] - end.$1[i]).abs() > 8) diff++;
      }
      expect(diff, lessThan(40), reason: '0 과 1 은 (거의) 같은 그림');
      // 알갱이 하나만: 조금 뒤엔 아래로 내려가 있다.
      Future<double> cy(double t) async {
        final r = (await tester.runAsync(
          () => render(
            const [
              Glitter(1 / 40, GlitterRegion.falling, [Color(0xFFFF0000)], bit: GlitterBit.heart),
            ],
            [face],
            t: t,
          ),
        ))!;
        final (px, w, h) = r;
        var (sum, n) = (0.0, 0);
        for (var i = 0; i < w * h; i++) {
          if (px[i * 4 + 3] > 30) {
            sum += i ~/ w;
            n++;
          }
        }
        return sum / n;
      }

      final y1 = await cy(0.1);
      final y2 = await cy(0.15);
      expect(y2, greaterThan(y1 + 0.5), reason: '떨어진다');
      // 얼굴 둘레 넓게 (머리 위부터 턱 아래까지).
      expect(inked(b, Rect.fromLTRB(0, 0, 400, p.headTop.dy)), greaterThan(0));
    });

    testWidgets('오로라 가루는 무지갯빛 — 같은 자리에 흰 가루보다 색이 섞여 있다', (tester) async {
      final holo = (await tester.runAsync(
        () => render(
          const [
            Glitter(1, GlitterRegion.face, [Color(0xFFFFFFFF)], holo: true),
          ],
          [face],
        ),
      ))!;
      final (px, _, _) = holo;
      var colored = 0;
      for (var i = 0; i < px.length; i += 4) {
        if (px[i + 3] < 120) continue;
        final hi = math.max(px[i], math.max(px[i + 1], px[i + 2]));
        final lo = math.min(px[i], math.min(px[i + 1], px[i + 2]));
        if (hi - lo > 60) colored++;
      }
      expect(colored, greaterThan(30));
    });
  });

  group('여러 상황', () {
    final newIds = [
      for (final e in builtInFaceEffects)
        if (const {
          'panda',
          'glasses_cat_eye',
          'glasses_butterfly',
          'glasses_aviator',
          'glasses_slim',
          'glasses_flower',
          'glasses_square_pink',
          'glasses_shield',
          'glasses_crystal',
          'glasses_pearl_chain',
          'glitter_holo',
          'glitter_gold_dust',
          'glitter_eyelids',
          'glitter_lips',
          'glitter_rose',
          'glitter_rain',
          'glitter_silver_snow',
          'heart_rain',
          'star_stickers',
        }.contains(e.id))
          e.id,
    ];

    test('새 효과 19개가 목록에 다 있다', () => expect(newIds, hasLength(19)));

    testWidgets('기울인 얼굴·작은 얼굴·두 명·옆으로 돈 얼굴에서도 다 그려지고, 얼굴이 없으면 아무것도 안 그린다', (tester) async {
      // 옆얼굴: 테두리가 한쪽으로 몰려 있다(눈이 테두리 한쪽으로 치우침).
      final side = testFace();
      final turned = FaceGeometry(
        oval: [for (final q in side.oval) Offset(q.dx * 0.7 + 0.2, q.dy)],
        leftEye: side.leftEye,
        rightEye: side.rightEye,
        leftBrow: side.leftBrow,
        rightBrow: side.rightBrow,
        noseBottom: side.noseBottom,
        upperLip: side.upperLip,
        mouth: side.mouth,
      );
      final cases = {
        '기울기': [testFace(tilt: 0.5)],
        '작은 얼굴': [testFace(size: 0.35)],
        '두 명': [testFace(cx: 0.28, size: 0.5), testFace(cx: 0.72, size: 0.5)],
        '옆얼굴': [turned],
      };
      await tester.runAsync(() async {
        for (final id in newIds) {
          final parts = facePartsOf(fx(id));
          expect(inked(await render(parts, const []), whole), 0, reason: id);
          for (final MapEntry(:key, :value) in cases.entries) {
            expect(
              inked(await render(parts, value, t: 0.5), whole),
              greaterThan(5),
              reason: '$id · $key',
            );
          }
        }
      });
    });

    testWidgets('작은 얼굴엔 효과도 작게 (그린 양이 얼굴 크기를 따른다)', (tester) async {
      final parts = facePartsOf(fx('glasses_cat_eye'));
      final big = (await tester.runAsync(() => render(parts, [testFace()])))!;
      final small = (await tester.runAsync(() => render(parts, [testFace(size: 0.4)])))!;
      expect(inked(small, whole), lessThan(inked(big, whole) * 0.5));
    });

    test('반짝이만으로 된 효과는 양을 0 으로 내려도 빈 화면이 되지 않는다', () {
      for (final id in ['glitter_rain', 'glitter_silver_snow']) {
        expect(facePartsOf(fx(id), glitter: 0).whereType<Glitter>(), hasLength(1), reason: id);
      }
      expect(facePartsOf(fx('glitter_rose'), glitter: 0).whereType<Glitter>(), isEmpty);
    });
  });

  testWidgets('효과 판: 글리터 묶음이 있고, 칸마다 실제 효과 그림이 그려진다', (tester) async {
    // 견본 얼굴 그림은 진짜 시간에 풀린다 → 미리 풀어 둔다.
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final model = await tester.runAsync(() => container.read(faceModelProvider.future));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [faceModelProvider.overrideWith((_) => model!)],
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
    expect(find.byKey(const ValueKey('faceFx.cat')), findsNothing, reason: '다른 묶음 효과는 안 보임');
  });
}
