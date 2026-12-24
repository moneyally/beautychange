import 'dart:math' as math;
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart' show warpForward;
import 'package:edit_core/edit_core.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/face_fixture.dart';

/// 얼굴 부위 도구 (중안부·코·입·눈·눈썹·이마·광대, ADR 0039): 말한 자리만 움직이고 옆 부위는 그대로인가.
void main() {
  const size = Size(1000, 1000);
  final face = testFace();
  Offset px(Offset p) => Offset(p.dx * 1000, p.dy * 1000);

  // 얼굴 점 (testFace: 눈 y 450, 코 밑 575, 입 620~660, 턱 830, 이마 끝 230, 얼굴 폭 440).
  const points = {
    'eyeL': Offset(400, 450),
    'eyeR': Offset(600, 450),
    'browL': Offset(400, 390),
    'browR': Offset(600, 390),
    'nose': Offset(500, 573),
    'wingL': Offset(445, 560),
    'wingR': Offset(555, 560),
    'bridgeL': Offset(480, 500),
    'bridgeR': Offset(520, 500),
    'mouthL': Offset(450, 640),
    'mouthR': Offset(550, 640),
    'lipTop': Offset(500, 620),
    'lipBottom': Offset(500, 660),
    'chin': Offset(500, 828),
    'hairline': Offset(500, 232),
    'jaw': Offset(410, 803),
    'sideL': Offset(284, 500),
    'sideR': Offset(716, 500),
  };

  Reshape one(String tool, double v) => Reshape({tool: v});

  /// 값 [v] 를 걸면 점이 어디로 가나 (옮겨 간 만큼).
  Map<String, Offset> moved(Reshape v, {FaceGeometry? of}) {
    final ws = orderedWarps(faceWarps(of ?? face, v, size));
    return {for (final e in points.entries) e.key: warpForward(e.value, ws) - e.value};
  }

  void still(Map<String, Offset> m, Iterable<String> names, {double within = 1.2}) {
    for (final n in names) {
      expect(m[n]!.distance, lessThan(within), reason: '$n 은 그대로');
    }
  }

  test('중안부 줄이기: 눈은 그대로, 코 밑·입·턱이 같은 만큼 올라온다', () {
    final m = moved(one('face.midface.length', -1));
    still(m, ['eyeL', 'eyeR', 'browL', 'browR', 'hairline']);
    final up = m['nose']!.dy;
    expect(up, lessThan(-18));
    for (final n in ['mouthL', 'mouthR', 'lipTop', 'lipBottom', 'chin']) {
      expect(m[n]!.dy, closeTo(up, 1.5), reason: '$n: 입·턱 모양은 안 바뀌고 통째로 따라온다');
      expect(m[n]!.dx.abs(), lessThan(0.5));
    }
  });

  test('중안부 늘이기: 같은 자리가 아래로', () {
    final m = moved(one('face.midface.length', 1));
    still(m, ['eyeL', 'eyeR', 'browL', 'browR']);
    expect(m['nose']!.dy, greaterThan(18));
    expect(m['chin']!.dy, greaterThan(18));
  });

  test('코 크기·콧볼·콧대: 코만 양쪽에서 같은 만큼 좁아지고 넓어진다', () {
    for (final (tool, l, r, least) in [
      ('face.nose.size', 'wingL', 'wingR', 4.0),
      ('face.nose.wing', 'wingL', 'wingR', 3.5),
      ('face.nose.bridge', 'bridgeL', 'bridgeR', 3.0),
    ]) {
      final slim = moved(one(tool, -1));
      expect(slim[l]!.dx, greaterThan(least), reason: tool);
      expect(slim[r]!.dx, closeTo(-slim[l]!.dx, 0.5), reason: '$tool: 좌우 같은 만큼');
      final wide = moved(one(tool, 1));
      expect(wide[l]!.dx, lessThan(-least), reason: tool);
      for (final m in [slim, wide]) {
        still(m, ['eyeL', 'eyeR', 'mouthL', 'mouthR', 'lipBottom', 'chin', 'sideL', 'sideR']);
      }
    }
  });

  test('코끝: 위(−)·아래(+)로, 눈·입꼬리·턱은 그대로', () {
    final up = moved(one('face.nose.tip', -1));
    expect(up['nose']!.dy, lessThan(-6));
    still(up, ['eyeL', 'eyeR', 'mouthL', 'mouthR', 'chin']);
    expect(moved(one('face.nose.tip', 1))['nose']!.dy, greaterThan(6));
  });

  test('인중: 입만 움직이고 코·턱 끝은 그대로 (코와 입술이 겹치지 않게 막힌다)', () {
    final short = moved(one('face.philtrum', -1));
    still(short, ['nose', 'wingL', 'wingR', 'chin', 'eyeL']);
    expect(short['lipTop']!.dy, lessThan(-8));
    expect(short['lipTop']!.dy, greaterThan(-45 * 0.5), reason: '코 밑~윗입술(45) 의 절반을 넘게 붙지 않는다');
    expect(moved(one('face.philtrum', 1))['lipTop']!.dy, greaterThan(8));
  });

  test('인중: 고개를 돌려 입이 옆에 있어도 턱선은 안 끌린다', () {
    // 옆으로 돌린 얼굴 흉내: 입·코만 옆으로 70.
    List<Offset> slide(List<Offset> ps) => [for (final p in ps) p + const Offset(0.07, 0)];
    final turned = FaceGeometry(
      oval: face.oval,
      leftEye: face.leftEye,
      rightEye: face.rightEye,
      noseBottom: slide(face.noseBottom),
      upperLip: slide(face.upperLip),
      mouth: slide(face.mouth),
    );
    for (final v in [-1.0, 1.0]) {
      final ws = orderedWarps(faceWarps(turned, one('face.philtrum', v), size));
      const lip = Offset(570, 640);
      final mid = (warpForward(lip, ws) - lip).dy;
      expect(mid.abs(), greaterThan(8));
      for (final x in [520.0, 620.0]) {
        final corner = Offset(x, 640);
        expect((warpForward(corner, ws) - corner).dy, closeTo(mid, 1.5), reason: '입이 비뚤어지지 않는다');
      }
      for (final p in face.oval) {
        expect((warpForward(px(p), ws) - px(p)).distance, lessThan(2.5), reason: '$v $p');
      }
    }
  });

  test('입 크기·입술 두께·미소: 코와 턱은 그대로', () {
    final big = moved(one('face.mouth.size', 1));
    expect(big['mouthL']!.dx, lessThan(-4));
    expect(big['mouthR']!.dx, greaterThan(4));
    final thick = moved(one('face.lips.thickness', 1));
    expect(thick['lipBottom']!.dy - thick['lipTop']!.dy, greaterThan(3));
    final smile = moved(one('face.mouth.smile', 1));
    for (final n in ['mouthL', 'mouthR']) {
      expect(smile[n]!.dy, lessThan(-8), reason: '입꼬리가 올라간다');
    }
    expect(smile['mouthL']!.dx, lessThan(0));
    expect(smile['mouthR']!.dx, greaterThan(0));
    expect(smile['lipBottom']!.distance, lessThan(1), reason: '입 가운데는 그대로');
    for (final m in [big, thick, smile]) {
      still(m, ['eyeL', 'eyeR', 'nose', 'chin', 'sideL', 'sideR']);
    }
  });

  test('눈 사이·눈꼬리·눈 세로: 눈만, 두 눈이 거울처럼', () {
    final far = moved(one('face.eyes.distance', 1));
    expect(far['eyeL']!.dx, lessThan(-8));
    expect(far['eyeR']!.dx, closeTo(-far['eyeL']!.dx, 0.3));
    final tilt = orderedWarps(faceWarps(face, one('face.eyes.tilt', 1), size));
    for (final side in [-1.0, 1.0]) {
      final c = Offset(500 + side * 100, 450);
      final outer = c + Offset(side * 30, 0);
      final inner = c - Offset(side * 30, 0);
      expect((warpForward(outer, tilt) - outer).dy, lessThan(-2), reason: '바깥 눈꼬리가 올라간다');
      expect((warpForward(inner, tilt) - inner).dy, greaterThan(2), reason: '안쪽은 내려간다 (돌리기)');
    }
    final open = orderedWarps(faceWarps(face, one('face.eyes.height', 1), size));
    const lid = Offset(400, 438);
    expect((warpForward(lid, open) - lid).dy, lessThan(-2));
    for (final v in [
      one('face.eyes.distance', 1),
      one('face.eyes.tilt', 1),
      one('face.eyes.height', 1),
    ]) {
      still(moved(v), ['nose', 'mouthL', 'mouthR', 'chin', 'hairline', 'sideL']);
    }
  });

  test('눈썹 높이·각도·두께: 눈은 그대로', () {
    final up = moved(one('face.brows.height', 1));
    expect(up['browL']!.dy, lessThan(-8));
    expect(up['browR']!.dy, lessThan(-8));
    final tilt = orderedWarps(faceWarps(face, one('face.brows.tilt', 1), size));
    const tail = Offset(365, 393);
    expect((warpForward(tail, tilt) - tail).dy, lessThan(-2), reason: '꼬리가 올라간다');
    final thick = orderedWarps(faceWarps(face, one('face.brows.thickness', 1), size));
    const edge = Offset(400, 383);
    expect((warpForward(edge, thick) - edge).dy, lessThan(-1.5));
    for (final v in [
      one('face.brows.height', -1),
      one('face.brows.tilt', 1),
      one('face.brows.thickness', 1),
    ]) {
      still(moved(v), ['eyeL', 'eyeR', 'nose', 'hairline', 'chin']);
    }
  });

  test('이마·광대: 눈썹 아래·얼굴 가운데는 그대로', () {
    final high = moved(one('face.forehead.height', 1));
    expect(high['hairline']!.dy, lessThan(-15), reason: '이마 끝이 위로');
    still(high, ['browL', 'browR', 'eyeL', 'nose', 'chin']);
    final slim = moved(one('face.cheekbone', -1));
    expect(slim['sideL']!.dx, greaterThan(5));
    expect(slim['sideR']!.dx, lessThan(-5));
    still(slim, ['nose', 'mouthL', 'chin', 'hairline']);
  });

  test('중안부와 턱을 같이 걸어도 턱은 옮겨 간 턱 끝에서 늘어난다', () {
    final both = moved(const Reshape({'face.midface.length': -1, 'face.chin.length': 1}));
    final mid = moved(one('face.midface.length', -1));
    final chin = moved(one('face.chin.length', 1));
    expect(both['chin']!.dy, closeTo(mid['chin']!.dy + chin['chin']!.dy, 0.8));
    expect(both['lipBottom']!.dy, closeTo(mid['lipBottom']!.dy, 1), reason: '입술은 턱 길이에 안 끌린다');
  });

  test('눈 사이를 벌리고 눈을 키우면 옮겨 간 눈 가운데에서 커진다', () {
    final w = faceWarps(face, const Reshape({'face.eyes.distance': 1, 'face.eyes.size': 1}), size);
    final apart = moved(one('face.eyes.distance', 1));
    final centers = [for (final s in w.scales) s.c]..sort((a, b) => a.dx.compareTo(b.dx));
    expect((centers.first - (points['eyeL']! + apart['eyeL']!)).distance, lessThan(1.5));
    expect((centers.last - (points['eyeR']! + apart['eyeR']!)).distance, lessThan(1.5));
  });

  double minDet(FaceGeometry f, Reshape v) {
    final ws = orderedWarps(faceWarps(f, v, size));
    var least = double.infinity;
    for (var y = 120.0; y < 1000; y += 4) {
      for (var x = 180.0; x < 820; x += 4) {
        final u = warpSource(Offset(x, y), ws);
        final ux = warpSource(Offset(x + 0.5, y), ws) - u;
        final uy = warpSource(Offset(x, y + 0.5), ws) - u;
        least = math.min(least, (ux.dx * uy.dy - ux.dy * uy.dx) / 0.25);
      }
    }
    return least;
  }

  test('도구 하나씩 양 끝까지, 그리고 전부 한꺼번에 걸어도 어디에서도 접히지 않는다', () {
    // 윤곽이 다 있는 얼굴 + 눈·테두리만 있는 얼굴 (나머지는 비율로 짐작).
    final bare = FaceGeometry(oval: face.oval, leftEye: face.leftEye, rightEye: face.rightEye);
    for (final f in [face, bare]) {
      for (final id in reshapeTools) {
        final both = ToolRegistry.builtIn[id]!.params.first.min! < 0;
        for (final v in [1.0, if (both) -1.0]) {
          expect(minDet(f, one(id, v)), greaterThan(0.15), reason: '$id $v');
        }
      }
      expect(minDet(f, Reshape({for (final id in reshapeTools) id: 0.5})), greaterThan(0.05));
    }
  });

  test('기울어진 얼굴에서도 같은 모양이다 (돌린 결과 = 똑바른 결과를 돌린 것)', () {
    const rad = 0.4;
    final tilted = testFace(tilt: rad);
    Offset rot(Offset p) {
      final d = p - const Offset(500, 450);
      return Offset(
        500 + d.dx * math.cos(rad) - d.dy * math.sin(rad),
        450 + d.dx * math.sin(rad) + d.dy * math.cos(rad),
      );
    }

    for (final id in reshapeTools) {
      final a = orderedWarps(faceWarps(face, one(id, 0.8), size));
      final b = orderedWarps(faceWarps(tilted, one(id, 0.8), size));
      for (final p in points.values) {
        expect(
          (warpSource(rot(p), b) - rot(warpSource(p, a))).distance,
          lessThan(1),
          reason: '$id $p',
        );
      }
    }
  });

  test('왼눈·오른눈이 바뀌어 와도 같은 결과다', () {
    final swapped = testFace(swapEyes: true);
    for (final id in [
      'face.eyes.tilt',
      'face.eyes.distance',
      'face.brows.tilt',
      'face.brows.height',
    ]) {
      final a = moved(one(id, 1));
      final b = moved(one(id, 1), of: swapped);
      for (final n in points.keys) {
        expect((a[n]! - b[n]!).distance, lessThan(0.5), reason: '$id $n');
      }
    }
  });

  test('얼굴형 도구는 모두 값이 실제로 그림을 바꾼다 (눌러도 아무 일 없는 막대가 없다)', () {
    for (final id in reshapeTools) {
      final most = [for (final d in moved(one(id, 1)).values) d.distance].reduce(math.max);
      final w = faceWarps(face, one(id, 1), size);
      expect(w.isEmpty, isFalse, reason: id);
      // 자리 가운데를 도는 도구는 가운데 점이 안 움직인다 (위 시험이 눈꼬리·눈꺼풀·눈썹 꼬리로 본다).
      if (const {
        'face.eyes.size',
        'face.eyes.height',
        'face.eyes.tilt',
        'face.brows.tilt',
      }.contains(id)) {
        continue;
      }
      expect(most, greaterThan(1.5), reason: id);
    }
  });

  test('계획의 0 은 앞에서 모두에게 건 값을 그 사람에게서만 지운다', () {
    final plan = RenderPlan.build(
      EditStack.empty
          .apply(
            EditOp(
              id: 'a',
              type: 'face.nose.wing',
              params: const {'amount': -25},
              createdAt: DateTime(2026),
            ),
          )
          .apply(
            EditOp(
              id: 'b',
              type: 'face.nose.wing',
              params: const {'amount': 0},
              target: const OpTarget(faceId: 7),
              createdAt: DateTime(2026),
            ),
          ),
    );
    expect(reshapeOf(plan)['face.nose.wing'], -0.5);
    expect(reshapeOf(plan, face: 7), noReshape);
  });
}
