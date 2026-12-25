import 'dart:math' as math;
import 'dart:typed_data';

import 'package:edit_core/edit_core.dart';
import 'package:test/test.dart';

/// 회색 바탕에 [tilt]° 기운 사진: [paint] 가 반듯한 자리(가운데 기준)의 밝기를 정한다.
Uint8List _photo(int w, int h, double tilt, double Function(double x, double y) paint) {
  final out = Uint8List(w * h * 4);
  final rad = tilt * math.pi / 180;
  final rnd = math.Random(3);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      // 계단이 안 지게 네 점 평균.
      var v = 0.0;
      for (final (sx, sy) in const [(0.25, 0.25), (0.75, 0.25), (0.25, 0.75), (0.75, 0.75)]) {
        final dx = x + sx - w / 2;
        final dy = y + sy - h / 2;
        v += paint(
          dx * math.cos(rad) + dy * math.sin(rad),
          -dx * math.sin(rad) + dy * math.cos(rad),
        );
      }
      final g = (v / 4 + rnd.nextDouble() * 3).round().clamp(0, 255);
      out.setAll((y * w + x) * 4, [g, g, g, 255]);
    }
  }
  return out;
}

double? _tilt(Uint8List px, int w, int h) => Horizon.tiltOf(Horizon.linesIn(px, w, h), w, h);

/// 창문이 줄지어 있는 건물.
double _building(double x, double y) => (x.abs() % 70 < 34 && y.abs() % 80 < 46) ? 60 : 190;

void main() {
  group('각도 나누기', () {
    test('90° 씩 돌린 것과 조금 기울인 것으로 나누고, 도로 합치면 같다', () {
      expect(splitAngle(0), (quarter: 0, tilt: 0.0));
      expect(splitAngle(90), (quarter: 1, tilt: 0.0));
      expect(splitAngle(93.4), (quarter: 1, tilt: 3.4));
      expect(splitAngle(356.6), (quarter: 0, tilt: -3.4));
      expect(splitAngle(-3.4), (quarter: 0, tilt: -3.4));
      for (var q = 0; q < 4; q++) {
        for (var t = -400; t <= 400; t += 7) {
          final s = splitAngle(joinAngle(q, t / 10));
          expect((s.quarter, s.tilt), (q, t / 10));
        }
      }
    });

    test('저장 값은 0 이상 360 미만, 딱 떨어지면 정수', () {
      expect(cleanAngle(360), 0);
      expect(cleanAngle(359.98), 0);
      expect(cleanAngle(90.0), isA<int>());
      expect(cleanAngle(-90), 270);
      expect(cleanAngle(double.nan), 0);
      expect(joinAngle(-1, 0), 270);
      expect(joinAngle(0, -0.1), 359.9);
    });

    test('기울인 만큼만 키운다: 네 모서리가 비지 않는다', () {
      expect(tiltCover(300, 400, 0), 1);
      for (final t in [-40.0, -7.3, 0.4, 12.0, 40.0]) {
        final k = tiltCover(300, 400, t);
        final r = t * math.pi / 180;
        for (final (sx, sy) in const [(1, 1), (1, -1), (-1, 1), (-1, -1)]) {
          final x = sx * 150 * math.cos(r) + sy * 200 * math.sin(r);
          final y = -sx * 150 * math.sin(r) + sy * 200 * math.cos(r);
          expect(x.abs(), lessThanOrEqualTo(150 * k + 1e-6), reason: '$t');
          expect(y.abs(), lessThanOrEqualTo(200 * k + 1e-6), reason: '$t');
        }
      }
    });
  });

  group('자동 수평', () {
    test('건물(세로·가로선)은 0.3° 안으로 맞힌다', () {
      for (final t in [-6.0, -2.5, 0.0, 1.2, 7.0]) {
        expect(_tilt(_photo(480, 640, t, _building), 480, 640), closeTo(t, 0.3), reason: '$t');
      }
    });

    test('바다처럼 화면을 가로지르는 한 줄도 맞힌다', () {
      double sea(double x, double y) => y < 20 ? 210 : (y < 60 ? 90 : 110);
      expect(_tilt(_photo(640, 420, 2.4, sea), 640, 420), closeTo(2.4, 0.3));
    });

    test('선이 없거나 제각각이면 모른다고 한다', () {
      expect(_tilt(_photo(300, 400, 0, (_, _) => 128), 300, 400), isNull);
      double blob(double x, double y) => 128 + 90 * math.sin(x / 31) * math.cos(y / 23);
      expect(_tilt(_photo(300, 400, 0, blob), 300, 400), isNull);
      expect(Horizon.linesIn(Uint8List(16), 2, 2), isEmpty);
    });

    test('세로와 가로가 다른 말을 하면 (원근) 모른다고 한다', () {
      Segment line(double x, double y, double deg, double len) {
        final r = deg * math.pi / 180;
        return (x1: x, y1: y, x2: x + math.cos(r) * len, y2: y + math.sin(r) * len);
      }

      final up = [for (var i = 0; i < 5; i++) line(100.0 + i * 100, 50, 90, 300)];
      final across = [for (var i = 0; i < 5; i++) line(50, 80.0 + i * 70, 5, 400)];
      expect(Horizon.tiltOf([...up, ...across], 640, 480), isNull);
      expect(Horizon.tiltOf(up, 640, 480), 0);
      expect(Horizon.tiltOf(across, 640, 480), isNotNull, reason: '긴 난간 한 줄이면 믿는다');
      // 높이가 제각각인 짧은 가로선(비스듬히 본 진열대)은 믿지 않는다.
      final shelf = [for (var i = 0; i < 12; i++) line(40.0 + i * 45, 30.0 + i * 35, 5, 60)];
      expect(Horizon.tiltOf(shelf, 640, 480), isNull);
      // 한 기둥뿐인 세로선도 (전봇대가 기울었을 수 있다).
      final pole = [line(300, 0, 93, 400), line(308, 0, 93, 400), line(312, 0, 93, 400)];
      expect(Horizon.tiltOf(pole, 640, 480), isNull);
    });

    test('8° 넘게 기운 건 일부러 찍은 것으로 보고 두지 않는다', () {
      expect(_tilt(_photo(480, 640, 11, _building), 480, 640), isNull);
    });
  });

  test('도구 값: 각도는 0.1° 까지 남긴다', () {
    final angle = ToolRegistry.builtIn['edit.rotate']!.param('angle')!;
    expect(angle.normalize(3.44), 3.4);
    expect(angle.normalize(-3), 357);
    expect(angle.normalize(450), 90);
  });
}
