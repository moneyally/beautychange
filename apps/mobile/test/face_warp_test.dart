import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

/// 가짜 얼굴: 가운데 (0.5, 0.5), 반지름 0.2 원 테두리 36점 + 눈 두 개.
FaceGeometry roundFace() => FaceGeometry(
  oval: [
    for (var i = 0; i < 36; i++)
      Offset(0.5 + 0.2 * math.sin(i * math.pi / 18), 0.5 + 0.2 * math.cos(i * math.pi / 18)),
  ],
  leftEye: const [Offset(0.40, 0.44), Offset(0.44, 0.43), Offset(0.48, 0.44), Offset(0.44, 0.45)],
  rightEye: const [Offset(0.52, 0.44), Offset(0.56, 0.43), Offset(0.60, 0.44), Offset(0.56, 0.45)],
);

const size = Size(1000, 1000);

RenderPlan plan(String tool, int amount) => RenderPlan.build(
  EditStack.empty.apply(
    EditOp(id: 'a', type: tool, params: {'amount': amount}, createdAt: DateTime(2026, 12, 21)),
  ),
);

void main() {
  group('국소 휘기 식 (Gustafsson 1993)', () {
    const move = TranslateWarp(Offset(100, 100), Offset(20, 0), 50);

    test('옮기기: 반경 밖은 그대로, 안은 옮긴 쪽 반대에서 가져온다(= 내용이 옮긴 쪽으로 간다)', () {
      expect(move.source(const Offset(200, 100)), const Offset(200, 100));
      final u = move.source(const Offset(110, 100));
      expect(u.dx, lessThan(110));
      expect(u.dy, 100);
    });

    test('옮기기: 반경 경계에서 끊기지 않는다', () {
      final inside = move.source(const Offset(149.99, 100));
      expect((inside - const Offset(149.99, 100)).distance, lessThan(0.01));
    });

    test('키우기(a>0): 가운데 둘레를 가운데 쪽에서 가져와 커 보이고, 경계·가운데는 그대로', () {
      const scale = ScaleWarp(Offset(100, 100), 0.5, 40);
      final u = scale.source(const Offset(120, 100));
      expect(u.dx, lessThan(120));
      expect(u.dx, greaterThan(100));
      expect(scale.source(const Offset(100, 100)), const Offset(100, 100));
      expect((scale.source(const Offset(139.99, 100)).dx - 139.99).abs(), lessThan(0.01));
      expect(scale.source(const Offset(170, 100)), const Offset(170, 100), reason: '반경 밖은 그대로');
    });

    test('줄이기(a<0): 바깥 쪽에서 가져와 작아 보인다', () {
      const scale = ScaleWarp(Offset(100, 100), -0.3, 40);
      expect(scale.source(const Offset(120, 100)).dx, greaterThan(120));
    });

    test('여러 휘기는 나중 것부터 거꾸로 적용한다', () {
      const a = TranslateWarp(Offset(100, 100), Offset(10, 0), 60);
      const b = ScaleWarp(Offset(100, 100), 0.4, 60);
      const x = Offset(115, 100);
      expect(warpSource(x, [a, b]), a.source(b.source(x)));
    });
  });

  group('얼굴형 값', () {
    test('계획에서 읽는다 (0~100 → 0~1, -50~50 → -1~1)', () {
      expect(reshapeOf(plan('face.shape.slim', 60))['face.shape.slim'], 0.6);
      expect(reshapeOf(plan('face.chin.length', -25))['face.chin.length'], -0.5);
      expect(reshapeOf(plan('face.eyes.size', 100))['face.eyes.size'], 1.0);
      expect(reshapeOf(RenderPlan.build(EditStack.empty)), noReshape);
    });

    test('만 14세 미만 상한은 계획이 이미 적용한 값을 그대로 쓴다', () {
      final minor = RenderPlan.build(
        EditStack.empty.apply(
          EditOp(
            id: 'a',
            type: 'face.shape.slim',
            params: const {'amount': 100},
            createdAt: DateTime(2026, 12, 21),
          ),
        ),
        policy: const PolicyContext(ageBand: AgeBand.under14),
      );
      expect(reshapeOf(minor)['face.shape.slim'], lessThan(1.0));
    });

    test('값이 모두 0 이면 휘기가 없다', () {
      final w = faceWarps(roundFace(), noReshape, size);
      expect(w.moves, isEmpty);
      expect(w.scales, isEmpty);
    });
  });

  group('얼굴에 걸기', () {
    test('갸름하게: 아래 볼선 위 점은 얼굴 바깥에서 가져온다 (볼선이 안으로 들어옴)', () {
      final w = orderedWarps(faceWarps(roundFace(), reshapeOf(plan('face.shape.slim', 100)), size));
      // 아래 오른쪽 볼선 근처 (50°).
      final p = Offset(
        500 + 200 * math.sin(50 * math.pi / 180),
        500 + 200 * math.cos(50 * math.pi / 180),
      );
      final inner = p + Offset(-10 * math.sin(50 * math.pi / 180), 0);
      final u = warpSource(inner, w);
      expect(u.dx, greaterThan(inner.dx), reason: '안쪽 점이 바깥 내용을 가져온다');
      // 이마(위쪽 180°)는 그대로.
      const top = Offset(500, 300);
      expect((warpSource(top, w) - top).distance, lessThan(0.5));
    });

    test('눈 크게: 눈 둘레 점이 눈 가운데 쪽에서 가져온다', () {
      final w = orderedWarps(faceWarps(roundFace(), reshapeOf(plan('face.eyes.size', 100)), size));
      const eye = Offset(440, 440);
      const near = Offset(460, 440);
      final u = warpSource(near, w);
      expect((u - eye).distance, lessThan((near - eye).distance));
    });

    test('턱 길게: 턱 끝 아래 점이 위에서 가져온다 (턱이 내려옴)', () {
      final w = orderedWarps(faceWarps(roundFace(), reshapeOf(plan('face.chin.length', 50)), size));
      const below = Offset(500, 705);
      expect(warpSource(below, w).dy, lessThan(below.dy));
    });

    test('같은 얼굴이면 그림 크기가 달라도 비율이 같은 모양이다 (미리보기·저장 같음)', () {
      final v = reshapeOf(plan('face.shape.slim', 80));
      final small = orderedWarps(faceWarps(roundFace(), v, const Size(500, 500)));
      final big = orderedWarps(faceWarps(roundFace(), v, size));
      const pBig = Offset(640, 620);
      final uBig = warpSource(pBig, big);
      final uSmall = warpSource(pBig / 2, small);
      expect((uSmall * 2 - uBig).distance, lessThan(0.01));
    });

    test('고개를 기울여도 같은 모양이다 (돌린 얼굴의 결과 = 똑바른 얼굴 결과를 돌린 것)', () {
      const deg = 30.0;
      const rad = deg * math.pi / 180;
      Offset rot(Offset p, Offset o) {
        final d = p - o;
        return o +
            Offset(
              d.dx * math.cos(rad) - d.dy * math.sin(rad),
              d.dx * math.sin(rad) + d.dy * math.cos(rad),
            );
      }

      final f = roundFace();
      const o = Offset(0.5, 0.5);
      final tilted = FaceGeometry(
        oval: [for (final p in f.oval) rot(p, o)],
        leftEye: [for (final p in f.leftEye) rot(p, o)],
        rightEye: [for (final p in f.rightEye) rot(p, o)],
      );
      for (final tool in [
        'face.shape.slim',
        'face.chin.length',
        'face.jaw.vline',
        'face.width',
        'face.eyes.size',
      ]) {
        final v = reshapeOf(plan(tool, 40));
        final straight = orderedWarps(faceWarps(f, v, size));
        final turned = orderedWarps(faceWarps(tilted, v, size));
        const center = Offset(500, 500);
        for (final p in const [
          Offset(560, 640),
          Offset(440, 660),
          Offset(500, 700),
          Offset(455, 440),
          Offset(640, 520),
        ]) {
          final want = rot(warpSource(p, straight), center);
          final got = warpSource(rot(p, center), turned);
          expect((got - want).distance, lessThan(0.5), reason: '$tool $p');
        }
      }
    });

    test('왼눈·오른눈 순서가 바뀌어 와도 같은 결과다', () {
      final f = roundFace();
      final swapped = FaceGeometry(oval: f.oval, leftEye: f.rightEye, rightEye: f.leftEye);
      final v = reshapeOf(plan('face.chin.length', 50));
      const p = Offset(500, 705);
      expect(
        warpSource(p, orderedWarps(faceWarps(swapped, v, size))),
        warpSource(p, orderedWarps(faceWarps(f, v, size))),
      );
    });

    test('모든 값을 끝까지 올려도 그림이 어디에서도 접히지 않는다 (경계 자국·겹침 없음)', () {
      // 실제 사진에서 옛 옮기기 식(Gustafsson 4.4.1)이 접혀 턱선이 깨졌다 — 접힘 = 야코비안 행렬식 ≤ 0.
      final face = roundFace();
      for (final v in <Reshape>[
        const Reshape({'face.shape.slim': 1}),
        const Reshape({'face.chin.length': 1}),
        const Reshape({'face.chin.length': -1}),
        const Reshape({'face.jaw.vline': 1, 'face.width': -1}),
        const Reshape({
          'face.shape.slim': 1,
          'face.shape.small': 1,
          'face.chin.length': 1,
          'face.jaw.vline': 1,
          'face.width': 1,
          'face.eyes.size': 1,
        }),
      ]) {
        final ws = orderedWarps(faceWarps(face, v, size));
        var minDet = double.infinity;
        for (var y = 200.0; y < 800; y += 3) {
          for (var x = 200.0; x < 800; x += 3) {
            final u = warpSource(Offset(x, y), ws);
            final ux = warpSource(Offset(x + 0.5, y), ws) - u;
            final uy = warpSource(Offset(x, y + 0.5), ws) - u;
            minDet = math.min(minDet, (ux.dx * uy.dy - ux.dy * uy.dx) / 0.25);
          }
        }
        expect(minDet, greaterThan(0.2), reason: '$v');
      }
    });

    test('옮기는 양은 반경의 절반을 넘지 않는다 (넘으면 접힐 수 있다)', () {
      final w = faceWarps(
        roundFace(),
        const Reshape({
          'face.shape.slim': 1,
          'face.chin.length': 1,
          'face.jaw.vline': 1,
          'face.width': 1,
        }),
        size,
      );
      for (final m in w.moves) {
        expect(m.d.distance, lessThanOrEqualTo(m.r * maxMoveRatio + 1e-9));
      }
    });

    test('배경 잠금: 얼굴 윤곽 밖(머리카락·배경)은 거의 안 움직이고 볼선은 움직인다', () {
      final ws = orderedWarps(
        faceWarps(roundFace(), reshapeOf(plan('face.shape.slim', 100)), size),
      );
      // 볼선(58°) 바로 안쪽은 움직이고, 윤곽에서 얼굴 폭 12% 밖은 그대로.
      Offset onFace(double deg, double radius) => Offset(
        500 + radius * math.sin(deg * math.pi / 180),
        500 + radius * math.cos(deg * math.pi / 180),
      );
      final cheek = onFace(58, 195);
      expect((warpSource(cheek, ws) - cheek).distance, greaterThan(3));
      for (final deg in [75.0, 58.0, 40.0, -58.0]) {
        final out = onFace(deg, 200 + 0.12 * 400);
        expect((warpSource(out, ws) - out).distance, lessThan(0.3), reason: '$deg°');
      }
    });

    test('턱 길이는 아랫입술 아래만 움직인다 (입술·코는 그대로)', () {
      final f = roundFace();
      final withMouth = FaceGeometry(
        oval: f.oval,
        leftEye: f.leftEye,
        rightEye: f.rightEye,
        mouth: const [Offset(0.46, 0.6), Offset(0.5, 0.61), Offset(0.54, 0.6)],
      );
      final ws = orderedWarps(faceWarps(withMouth, reshapeOf(plan('face.chin.length', 50)), size));
      for (final p in const [
        Offset(500, 600),
        Offset(480, 590),
        Offset(500, 560),
        Offset(500, 520),
      ]) {
        expect(warpSource(p, ws), p, reason: '입술·위쪽 $p');
      }
      const lowChin = Offset(500, 680);
      expect(
        warpSource(lowChin, ws).dy,
        lessThan(lowChin.dy - 3),
        reason: '턱 끝 근처는 위에서 가져온다 = 턱이 내려온다',
      );
      const neckFar = Offset(500, 900);
      expect(warpSource(neckFar, ws), neckFar, reason: '목 아래까지 통째로 밀리지 않는다');
    });

    test('세기는 얼굴 폭의 몇 % 안 (오픈소스 기준 2~5%) — 끝까지 올려도', () {
      final w = faceWarps(
        roundFace(),
        const Reshape({
          'face.shape.slim': 1,
          'face.chin.length': 1,
          'face.jaw.vline': 1,
          'face.width': 1,
        }),
        size,
      );
      for (final m in w.moves) {
        expect(m.d.distance, lessThanOrEqualTo(400 * 0.036), reason: '얼굴 폭 400 의 3.6% 안');
      }
      expect(w.bands.single.d.abs(), lessThanOrEqualTo(400 * 0.05 + 1e-9));
    });

    test('윤곽이 모자라는 얼굴은 건드리지 않는다', () {
      const bad = FaceGeometry(oval: [Offset(0.5, 0.5)], leftEye: [], rightEye: []);
      expect(faceWarps(bad, reshapeOf(plan('face.shape.slim', 100)), size).moves, isEmpty);
    });
  });
}
