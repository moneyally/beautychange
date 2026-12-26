// 얼굴 모델에 넣을 그림을 카메라 바이트에서 바로 만드는 길 (camera_frame.dart). 점마다 색으로 바꿔 섞던 예전 식과
// 같은 그림이어야 효과가 붙는 자리가 안 바뀐다. 예전 식은 여기에 그대로 적어 두고 견준다.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/camera/live/camera_frame.dart';
import 'package:flutter_test/flutter_test.dart';

const int _w = 90;
const int _h = 160;

/// 부드러운 얼룩 + 잔무늬. [loud] 면 아주 밝고 짙은 색까지 (색이 넘쳐 잘리는 자리).
CameraFrame _nv21({required int rotation, required bool mirror, int pad = 0, bool loud = false}) {
  final (w, h) = rotation == 90 || rotation == 270 ? (_h, _w) : (_w, _h);
  assert(pad == 0, 'NV21 은 줄 끝 여백이 없다');
  final bytes = Uint8List(w * h * 3 ~/ 2);
  final (mid, swing, tint) = loud ? (160, 75, 60) : (125, 45, 14);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      bytes[y * w + x] = (mid + swing * math.sin(x / 9) * math.cos(y / 7) + (x * 7 + y * 13) % 11)
          .round();
    }
  }
  for (var y = 0; y < h ~/ 2; y++) {
    for (var x = 0; x < w ~/ 2; x++) {
      bytes[w * h + y * w + x * 2] = (140 + tint * math.sin(x / 6)).round();
      bytes[w * h + y * w + x * 2 + 1] = (118 + tint * math.cos(y / 5)).round();
    }
  }
  return CameraFrame(
    width: w,
    height: h,
    format: FrameFormat.nv21,
    planes: [FramePlane(bytes, bytesPerRow: w)],
    rotation: rotation,
    mirror: mirror,
  );
}

CameraFrame _bgra() {
  const row = _w * 4 + 12;
  final bytes = Uint8List(row * _h);
  for (var y = 0; y < _h; y++) {
    for (var x = 0; x < _w; x++) {
      bytes.setAll(y * row + x * 4, [x * 2, y, (x * y) % 256, 255]);
    }
  }
  return CameraFrame(
    width: _w,
    height: _h,
    format: FrameFormat.bgra8888,
    planes: [FramePlane(bytes, bytesPerRow: row, bytesPerPixel: 4)],
  );
}

/// 예전 식: 네 점을 저마다 0~255 색으로 바꾼 다음 섞는다.
Float32List _oldSquare(CameraFrame f, double cx, double cy, double side, double turn, int n) {
  (int, int, int) near(int x, int y) {
    final (sx, sy) = f.sensorAt(x.clamp(0, f.uprightWidth - 1), y.clamp(0, f.uprightHeight - 1));
    return f.rgbAt(sx, sy);
  }

  final out = <double>[];
  final c = math.cos(turn) * side / n;
  final s = math.sin(turn) * side / n;
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      final u = x + 0.5 - n / 2;
      final v = y + 0.5 - n / 2;
      final sx = cx + u * c - v * s - 0.5;
      final sy = cy + u * s + v * c - 0.5;
      final (x0, y0) = (sx.floor(), sy.floor());
      final (fx, fy) = (sx - x0, sy - y0);
      final a = near(x0, y0);
      final b = near(x0 + 1, y0);
      final d = near(x0, y0 + 1);
      final e = near(x0 + 1, y0 + 1);
      double mix(int a, int b, int d, int e) =>
          (a * (1 - fx) * (1 - fy) + b * fx * (1 - fy) + d * (1 - fx) * fy + e * fx * fy) / 255;
      out
        ..add(mix(a.$1, b.$1, d.$1, e.$1))
        ..add(mix(a.$2, b.$2, d.$2, e.$2))
        ..add(mix(a.$3, b.$3, d.$3, e.$3));
    }
  }
  return Float32List.fromList(out);
}

Float32List _oldBoxed(CameraFrame f, int n) {
  final (w, h) = (f.uprightWidth, f.uprightHeight);
  final side = math.max(w, h).toDouble();
  final out = <double>[];
  for (var y = 0; y < n; y++) {
    for (var x = 0; x < n; x++) {
      var (r, g, b) = (0, 0, 0);
      for (final dy in [0.25, 0.75]) {
        for (final dx in [0.25, 0.75]) {
          final ux = ((x + dx) * side / n - (side - w) / 2).floor();
          final uy = ((y + dy) * side / n - (side - h) / 2).floor();
          if (ux < 0 || uy < 0 || ux >= w || uy >= h) continue;
          final (sx, sy) = f.sensorAt(ux, uy);
          final c = f.rgbAt(sx, sy);
          r += c.$1;
          g += c.$2;
          b += c.$3;
        }
      }
      out.addAll([r / 510 - 1, g / 510 - 1, b / 510 - 1]);
    }
  }
  return Float32List.fromList(out);
}

/// (가장 큰 차이, 평균 차이) — 0~255 눈금.
(double, double) _gap(Float32List a, Float32List b, double scale) {
  expect(a, hasLength(b.length));
  var most = 0.0;
  var sum = 0.0;
  for (var i = 0; i < a.length; i++) {
    final d = (a[i] - b[i]).abs() * scale;
    most = math.max(most, d);
    sum += d;
  }
  return (most, sum / a.length);
}

void main() {
  final frames = {
    for (final r in [0, 90, 180, 270])
      for (final m in [false, true]) 'NV21 $r° 거울 $m': _nv21(rotation: r, mirror: m),
    '아이폰 BGRA (줄 끝 여백)': _bgra(),
  };

  test('얼굴을 바로 세워 자른 그림이 예전 식과 같다 (돌림·거울·화면 밖으로 나간 네모까지)', () {
    for (final MapEntry(:key, :value) in frames.entries) {
      for (final (cx, cy, side, turn) in [
        (45.0, 80.0, 60.0, 0.0),
        (40.0, 70.0, 75.0, 0.4),
        (10.0, 12.0, 70.0, -0.7),
        (88.0, 155.0, 40.0, 2.9),
      ]) {
        final now = tiltedSquare(value, cx: cx, cy: cy, side: side, turn: turn, n: 48);
        final (most, mean) = _gap(now, _oldSquare(value, cx, cy, side, turn, 48), 255);
        // 예전엔 점마다 0~255 로 반올림했다 → 반올림 하나만큼은 다를 수 있다.
        expect(most, lessThan(0.6), reason: '$key $cx,$cy');
        expect(mean, lessThan(0.3), reason: '$key $cx,$cy');
      }
    }
  });

  test('색이 넘쳐 잘리는 아주 밝은 자리도 몇 단계 안이다', () {
    final f = _nv21(rotation: 270, mirror: true, loud: true);
    final now = tiltedSquare(f, cx: 45, cy: 80, side: 90, turn: 0.2, n: 64);
    final (most, mean) = _gap(now, _oldSquare(f, 45, 80, 90, 0.2, 64), 255);
    expect(most, lessThan(16));
    expect(mean, lessThan(0.5));
  });

  test('얼굴 네모 찾기 그림(가운데 담고 둘레는 검정)이 예전 식과 같다', () {
    for (final MapEntry(:key, :value) in frames.entries) {
      final now = letterboxed(value, n: 32);
      final (most, _) = _gap(now, _oldBoxed(value, 32), 127.5);
      expect(most, lessThan(0.6), reason: key);
      expect(now.first, -1, reason: '$key: 남는 데는 검정');
    }
  });
}
