import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/id_photo/id_photo_pixels.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';

/// 머리카락이 칸마다 몇 할인지 푼다 (ADR 0056 2차).
///
/// 부위 지도는 256칸이라 앞머리·옆머리 경계가 뭉개진다. 그대로 칠하면 이마에 얼룩이 지고 잔머리는 까맣게 남는다.
/// 그래서 경계에서는 지도 대신 **색**을 믿는다: 한 칸의 색 = 머리색·α + 살색·(1−α) 이므로, 가까운 확실한 머리색과
/// 확실한 살색(배경색)을 알면 α 가 나온다. 두 색이 비슷해서 못 가리는 데(어두운 배경)만 지도로 돌아간다.
///
/// 지도 셋([hair]·[body]·[face])은 0~255 이고 [rgba] 와 크기가 같다. [faces] 는 0~1.
HairMap? hairMatte(
  Uint8List rgba,
  int w,
  int h, {
  required Uint8List hair,
  required Uint8List body,
  required Uint8List face,
  required List<FaceSpots> faces,
}) {
  if (faces.isEmpty) return null;
  final n = w * h;
  final fw = faces.map((f) => f.width).reduce(math.max) * w;
  final p = Float32List(n);
  for (var i = 0; i < n; i++) {
    p[i] = hair[i] / 255;
  }
  final coarse = _Coarse(rgba, w, h);

  // 머리로 둘러싸인 어두운 구멍은 메운다 — 머리와 같은 색일 때만.
  final near = coarse.fill((i) => p[i] > 0.6, [fw * 0.12, fw * 0.3]);
  if (near == null) return null;
  final gap = fw * 0.2;
  final toHair = _distance(w, h, (i) => p[i] > 0.6);
  final toOpen = _distance(w, h, (i) => toHair[i] > gap);
  final c = Float32List(3);
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      if (toHair[i] == 0 || toHair[i] > gap || hair[i] > 250 || body[i] + face[i] > 191) continue;
      final closed = ((toOpen[i] - gap) / 3).clamp(0.0, 1.0);
      if (closed == 0) continue;
      near.sample((x + 0.5) / w, (y + 0.5) / h, c);
      var d = 0.0;
      for (var k = 0; k < 3; k++) {
        final v = rgba[i * 4 + k] / 255 - c[k];
        d += v * v;
      }
      p[i] = math.max(p[i], closed * (1 - _step(math.sqrt(d), 0.10, 0.22)));
    }
  }

  final inside = _distance(w, h, (i) => p[i] <= 0.9);
  final outside = _distance(w, h, (i) => p[i] > 0.12);
  final own = coarse.fill((i) => inside[i] > fw * 0.035, _scales(fw)) ?? near;
  final around = coarse.fill((i) => outside[i] > fw * 0.03, _scales(fw));
  if (around == null) return null;

  final rough = refineParts(
    Uint8List.fromList([for (final v in p) (v * 255).round()]),
    rgba,
    w,
    h,
    from: 0.1,
    to: 0.9,
  );
  final from35 = _distance(w, h, (i) => p[i] > 0.35);
  final from50 = _distance(w, h, (i) => p[i] > 0.5);
  final skin = boxMean(
    Float32List.fromList([for (var i = 0; i < n; i++) (body[i] + face[i]) / 255]),
    w,
    h,
    math.max(2, fw * 0.04).round(),
  );
  final touch = boxMean(
    Float32List.fromList([for (var i = 0; i < n; i++) face[i] / 255]),
    w,
    h,
    math.max(2, fw * 0.07).round(),
  );

  final alpha = Uint8List(n);
  final solid = Uint8List(n);
  final b = Float32List(3);
  for (var y = 0, i = 0; y < h; y++) {
    for (var x = 0; x < w; x++, i++) {
      if (from35[i] > fw * 0.2 && rough[i] < 0.004) continue;
      own.sample((x + 0.5) / w, (y + 0.5) / h, c);
      around.sample((x + 0.5) / w, (y + 0.5) / h, b);
      var (dot, len) = (0.0, 0.0);
      for (var k = 0; k < 3; k++) {
        final d = c[k] - b[k];
        dot += (rgba[i * 4 + k] / 255 - b[k]) * d;
        len += d * d;
      }
      // 머리에서 멀수록 더 또렷한 것만 머리카락으로 친다 (얼굴 그늘을 안 물들이게).
      final low = 0.19 - 0.12 * (1 - _step(from50[i], fw * 0.008, fw * 0.047));
      final mixed = ((dot / math.max(len, 1e-4) - low) / (0.94 - low)).clamp(0.0, 1.0);
      final sure = _step(math.sqrt(len), 0.10, 0.28);
      final onSkin = _step(skin[i], 0.15, 0.5);
      final reach =
          (1 - _step(from35[i], fw * 0.106, fw * 0.184)) * onSkin +
          (1 - _step(from35[i], fw * 0.018, fw * 0.057)) * (1 - onSkin);
      final deep = _step(inside[i], fw * 0.015, fw * 0.055);
      var a = math.max(sure * mixed + (1 - sure) * rough[i], _step(p[i], 0.75, 0.98) * 0.45);
      a *= reach;
      if (a > 0 && p[i] < 0.6) {
        a *= 1 - _spots(faces, (x + 0.5) / w, (y + 0.5) / h, w, h) * (1 - _step(p[i], 0.25, 0.6));
      }
      a = math.max(a, _step(inside[i], fw * 0.02, fw * 0.05) * _step(p[i], 0.9, 1));
      // 진짜 염색은 얼굴과 맞닿은 뿌리에 그늘이 남는다. 색으로 못 가린 둘레도 덜 칠한다 (가발처럼 뜨지 않게).
      a *= 1 - 0.38 * _step(touch[i], 0, 0.45);
      a *= math.max(deep, 0.55 + 0.45 * sure);
      alpha[i] = (a * 255).round();
      solid[i] = (deep * 255).round();
    }
  }
  return HairMap(w, h, alpha: alpha, solid: solid, own: own, around: around);
}

List<double> _scales(double fw) => [fw * 0.05, fw * 0.12, fw * 0.3];

double _step(double x, double a, double b) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// 눈·눈썹·코·입에 얼마나 드나 0~1 — 어두워도 머리카락이 아니다.
double _spots(List<FaceSpots> faces, double x, double y, int w, int h) {
  var most = 0.0;
  for (final f in faces) {
    final fw = f.width * w;
    void ring(double cx, double cy, double rx, double ry) {
      final (u, v) = ((x * w - cx) / rx, (y * h - cy) / ry);
      most = math.max(most, 1 - _step(u * u + v * v, 0.8, 1.3));
    }

    for (final e in [f.leftEye, f.rightEye]) {
      final (ex, ey) = (e.dx * w, e.dy * h);
      final ew = fw * 0.19;
      ring(ex, ey - ew * 0.1, ew * 0.75, ew * 0.45);
      ring(ex, ey - ew * 0.62, ew, ew * 0.42);
    }
    final mid = Offset.lerp(f.leftEye, f.rightEye, 0.5)!;
    ring(mid.dx * w, mid.dy * h + fw * 0.42, fw * 0.36, fw * 0.42);
  }
  return most;
}

/// 부위 지도를 사진의 결에 맞춰 두 번 다듬는다.
Float32List refineParts(
  Uint8List map,
  Uint8List rgba,
  int w,
  int h, {
  required double from,
  required double to,
}) {
  final long = math.max(w, h);
  final once = refineMask(
    PersonMask(w, h, map),
    rgba,
    w,
    h,
    radius: long ~/ 70,
    eps: 4e-4,
    from: 0,
    to: 1,
  );
  return refineMask(
    PersonMask(w, h, Uint8List.fromList([for (final v in once) (v * 255).round()])),
    rgba,
    w,
    h,
    radius: long ~/ 200,
    eps: 1e-4,
    from: from,
    to: to,
  );
}

/// 켜진 칸까지의 거리 (켜진 칸은 0). 두 번 훑어 어림한다 (3-4 체임퍼).
Float32List _distance(int w, int h, bool Function(int i) on) {
  const side = 1.0;
  const cross = 1.3507;
  final d = Float32List(w * h);
  for (var i = 0; i < d.length; i++) {
    d[i] = on(i) ? 0 : 1e9;
  }
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = y * w + x;
      var v = d[i];
      if (v == 0) continue;
      if (x > 0) v = math.min(v, d[i - 1] + side);
      if (y > 0) {
        v = math.min(v, d[i - w] + side);
        if (x > 0) v = math.min(v, d[i - w - 1] + cross);
        if (x < w - 1) v = math.min(v, d[i - w + 1] + cross);
      }
      d[i] = v;
    }
  }
  for (var y = h - 1; y >= 0; y--) {
    for (var x = w - 1; x >= 0; x--) {
      final i = y * w + x;
      var v = d[i];
      if (v == 0) continue;
      if (x < w - 1) v = math.min(v, d[i + 1] + side);
      if (y < h - 1) {
        v = math.min(v, d[i + w] + side);
        if (x < w - 1) v = math.min(v, d[i + w + 1] + cross);
        if (x > 0) v = math.min(v, d[i + w - 1] + cross);
      }
      d[i] = v;
    }
  }
  return d;
}

/// 네 칸에 한 칸으로 줄인 자리에서 가까운 색을 모은다 (멀리까지 봐도 가볍게).
class _Coarse {
  new(this.rgba, this.w, this.h) : cw = (w + _by - 1) ~/ _by, ch = (h + _by - 1) ~/ _by;

  static const _by = 4;

  final Uint8List rgba;
  final int w;
  final int h;
  final int cw;
  final int ch;

  /// [on] 인 칸들의 평균색을 칸마다. 가까이에 있으면 가까운 것, 없으면 더 먼 것. 하나도 없으면 null.
  ColorField? fill(bool Function(int i) on, List<double> radii) {
    final sums = [for (var k = 0; k < 4; k++) Float32List(cw * ch)];
    final all = List<double>.filled(4, 0);
    for (var y = 0, i = 0; y < h; y++) {
      final row = (y ~/ _by) * cw;
      for (var x = 0; x < w; x++, i++) {
        if (!on(i)) continue;
        final j = row + x ~/ _by;
        for (var k = 0; k < 3; k++) {
          sums[k][j] += rgba[i * 4 + k] / 255;
        }
        sums[3][j] += 1;
      }
    }
    for (var k = 0; k < 4; k++) {
      for (final v in sums[k]) {
        all[k] += v;
      }
    }
    if (all[3] == 0) return null;
    final out = [
      for (var k = 0; k < 3; k++) Float32List(cw * ch)..fillRange(0, cw * ch, all[k] / all[3]),
    ];
    const hold = 0.02 * _by * _by;
    for (final r in radii.reversed) {
      final m = [for (final s in sums) boxMean(s, cw, ch, math.max(1, (r / _by).round()))];
      for (var j = 0; j < cw * ch; j++) {
        for (var k = 0; k < 3; k++) {
          out[k][j] = (m[k][j] + out[k][j] * hold) / (m[3][j] + hold);
        }
      }
    }
    final rgb = Float32List(cw * ch * 3);
    for (var k = 0; k < 3; k++) {
      final soft = boxMean(out[k], cw, ch, 1);
      for (var j = 0; j < cw * ch; j++) {
        rgb[j * 3 + k] = soft[j];
      }
    }
    return ColorField(cw, ch, w / _by, h / _by, rgb);
  }
}
