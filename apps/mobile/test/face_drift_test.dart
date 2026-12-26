import 'dart:math' as math;

import 'package:beautychange/features/camera/fx/face_drift.dart';
import 'package:beautychange/features/camera/fx/face_smooth.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter_test/flutter_test.dart';

/// 얼굴 찾기가 늦는 만큼 앞질러 그리기.
void main() {
  final start = DateTime.utc(2026, 5);
  DateTime at(double s) => start.add(Duration(microseconds: (s * 1e6).round()));

  FaceGeometry face(Offset c) => FaceGeometry(
    oval: [
      for (var i = 0; i < 12; i++)
        c + Offset(math.cos(i * math.pi / 6) * 0.2, math.sin(i * math.pi / 6) * 0.15),
    ],
    leftEye: [c + const Offset(-0.08, -0.03)],
    rightEye: [c + const Offset(0.08, -0.03)],
    mouth: [c + const Offset(0, 0.08)],
  );

  /// 1초에 열다섯 번, 0.07초 늦게 나오는 답으로 [path] 를 따라간다. 화면(1초 30장)에서 효과가 얼굴에서 벗어난 정도(얼굴 폭 비율)를
  /// (앞지르지 않을 때, 앞지를 때) 로.
  (double, double) follow(Offset Function(double t) path) {
    final smooth = FaceSmoother();
    final drift = FaceDrift();
    var shown = Offset.zero;
    var (plain, ahead, n) = (0.0, 0.0, 0);
    var next = 0;
    for (var k = 0; k < 120; k++) {
      final t = k / 30;
      while (next / 15 + 0.07 <= t) {
        final shot = next / 15;
        final kept = smooth.push([face(path(shot))], Duration(microseconds: (shot * 1e6).round()));
        drift.push(kept, at(shot));
        shown = FaceGeometry.meanOf(kept.single.oval);
        next++;
      }
      if (t < 0.5) continue;
      final real = path(t);
      plain += math.pow((shown - real).distance / 0.4, 2);
      ahead += math.pow((shown + drift.shiftOf(0, at(t)) - real).distance / 0.4, 2);
      n++;
    }
    return (math.sqrt(plain / n), math.sqrt(ahead / n));
  }

  test('고개를 좌우로 흔들어도 효과가 얼굴에서 덜 벗어난다', () {
    final (plain, ahead) = follow((t) => Offset(0.5 + 0.12 * math.sin(2 * math.pi * 0.6 * t), 0.5));
    expect(plain, greaterThan(0.06));
    expect(ahead, lessThan(plain * 0.55), reason: '$plain → $ahead');
  });

  test('갑자기 멈춰도 지나쳐서 날아가지 않는다', () {
    final (plain, ahead) = follow((t) => Offset(0.2 + 0.3 * math.min(t, 1.5) / 1.5, 0.5));
    expect(ahead, lessThan(plain), reason: '$plain → $ahead');
  });

  test('가만히 있으면 떨지 않는다', () {
    final dice = math.Random(3);
    final drift = FaceDrift();
    for (var k = 0; k < 40; k++) {
      final c = Offset(
        0.5 + (dice.nextDouble() - 0.5) * 0.002,
        0.5 + (dice.nextDouble() - 0.5) * 0.002,
      );
      drift.push([face(c)], at(k / 15));
      expect(drift.shiftOf(0, at(k / 15 + 0.1)).distance, lessThan(0.0004));
    }
  });

  test('오래된 얼굴·새로 나온 얼굴은 앞지르지 않는다', () {
    final drift = FaceDrift()
      ..push([face(const Offset(0.3, 0.5))], at(0))
      ..push([face(const Offset(0.36, 0.5))], at(0.07));
    final near = drift.shiftOf(0, at(0.17)).dx;
    expect(near, greaterThan(0.03));
    // 0.13초 뒤로는 더 가지 않는다.
    expect(drift.shiftOf(0, at(5)).dx, closeTo(near * 1.3, 0.002));
    drift.push([face(const Offset(0.4, 0.5))], at(3));
    expect(drift.shiftOf(0, at(3.1)), Offset.zero);
    expect(drift.shiftOf(2, at(3.1)), Offset.zero);
  });
}
