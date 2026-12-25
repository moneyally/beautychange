import 'dart:math' as math;
import 'dart:typed_data';

import 'package:beautychange/features/id_photo/id_photo_pixels.dart';
import 'package:beautychange/features/id_photo/person_mask.dart';

/// 오려 낸 스티커 한 장 (투명 바탕, 알파를 곱하지 않은 색).
typedef Cutout = ({Uint8List rgba, int width, int height});

/// 사진에서 오려 내기 (ADR 0055). 전부 순수 함수 — 별도 Isolate 에서 돌린다.
///
/// [mask] 는 고를 곳의 지도(0~255, 그림보다 작아도 된다), [touch] 는 붓으로 고친 자리(그림과 같은 크기:
/// 128 = 그대로, 255 = 더하기, 0 = 빼기). 남는 게 없으면 null.
Cutout? cutSticker(
  Uint8List rgba,
  int w,
  int h, {
  required PersonMask? mask,
  Uint8List? touch,
  bool border = true,
}) {
  final n = w * h;
  final a = mask == null ? Float32List(n) : _smooth(refineMask(mask, rgba, w, h));
  _keepBig(a, touch, w, h);
  if (touch != null) {
    for (var i = 0; i < n; i++) {
      final t = touch[i];
      if (t > 128) a[i] = math.max(a[i], (t - 128) / 127);
      if (t < 128) a[i] *= t / 128;
    }
  }
  final box = _boxOf(a, w, h);
  if (box == null) return null;
  final color = _unmix(rgba, a, w, h);

  // 테두리·그림자 자리만큼 넓힌 칸으로 옮긴다.
  final side = math.max(box.right - box.left, box.bottom - box.top);
  final line = border ? math.max(3, side * _line).toDouble() : 0.0;
  final pad = border ? (line * 2.2).ceil() + 2 : 1;
  final ow = box.right - box.left + pad * 2;
  final oh = box.bottom - box.top + pad * 2;
  final (ox, oy) = (box.left - pad, box.top - pad);
  final alpha = Float32List(ow * oh);
  for (var y = box.top; y < box.bottom; y++) {
    for (var x = box.left; x < box.right; x++) {
      alpha[(y - oy) * ow + x - ox] = a[y * w + x];
    }
  }
  final white = border ? _outline(alpha, ow, oh, line) : null;
  if (white != null) {
    // 사진 끝에서 잘린 쪽엔 테두리를 두르지 않는다 (몸이 거기서 끝난 게 아니다).
    final cut = _cutSides(a, w, h);
    for (var y = 0; y < oh; y++) {
      for (var x = 0; x < ow; x++) {
        final (px, py) = (x + ox, y + oy);
        if ((cut.left && px < 0) ||
            (cut.right && px >= w) ||
            (cut.top && py < 0) ||
            (cut.bottom && py >= h)) {
          white[y * ow + x] = 0;
        }
      }
    }
  }
  final shade = white == null ? null : _shadow(white, ow, oh, line);

  final out = Uint8List(ow * oh * 4);
  for (var y = 0; y < oh; y++) {
    for (var x = 0; x < ow; x++) {
      final i = y * ow + x;
      final s = alpha[i];
      final o = white?[i] ?? 0.0;
      final d = shade?[i] ?? 0.0;
      final under = o + d * (1 - o); // 흰 테두리 밑의 그림자(검정)
      final all = s + under * (1 - s);
      if (all <= 0.004) continue;
      final (px, py) = (x + ox, y + oy);
      final inside = px >= 0 && py >= 0 && px < w && py < h;
      final from = inside ? (py * w + px) * 3 : 0;
      for (var c = 0; c < 3; c++) {
        final own = inside ? color[from + c] : 0.0;
        out[i * 4 + c] = ((own * s + 255 * o * (1 - s)) / all).round().clamp(0, 255);
      }
      out[i * 4 + 3] = (all * 255).round();
    }
  }
  return (rgba: out, width: ow, height: oh);
}

/// 흰 테두리 굵기 (조각 긴 변에 대한 비율).
const _line = 0.016;

/// 이보다 작은 조각은 버린다 (가장 큰 조각에 대한 넓이 비율).
const _crumb = 0.06;

Float32List _smooth(Float32List a) {
  for (var i = 0; i < a.length; i++) {
    final v = a[i];
    a[i] = v * v * (3 - 2 * v);
  }
  return a;
}

/// 떨어진 부스러기 지우기. 붓으로 더한 조각은 작아도 남긴다.
void _keepBig(Float32List a, Uint8List? touch, int w, int h) {
  final n = w * h;
  final label = Int32List(n);
  final area = <int>[0];
  final asked = <bool>[false];
  final stack = <int>[];
  for (var s = 0; s < n; s++) {
    if (label[s] != 0 || a[s] <= 0.5) continue;
    final id = area.length;
    area.add(0);
    asked.add(false);
    label[s] = id;
    stack.add(s);
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      area[id]++;
      if (touch != null && touch[i] > 128) asked[id] = true;
      final x = i % w;
      void go(int j) {
        if (label[j] == 0 && a[j] > 0.5) {
          label[j] = id;
          stack.add(j);
        }
      }

      if (x > 0) go(i - 1);
      if (x < w - 1) go(i + 1);
      if (i >= w) go(i - w);
      if (i < n - w) go(i + w);
    }
  }
  final most = area.reduce(math.max);
  final keep = Float32List(n);
  for (var i = 0; i < n; i++) {
    final id = label[i];
    if (id != 0 && (asked[id] || area[id] >= most * _crumb)) keep[i] = 1;
  }
  // 남길 조각 둘레의 반투명(머리카락 끝)까지 살린다.
  final near = boxMean(keep, w, h, math.max(3, math.max(w, h) ~/ 110));
  for (var i = 0; i < n; i++) {
    a[i] *= (near[i] * 6).clamp(0.0, 1.0);
  }
}

({int left, int top, int right, int bottom})? _boxOf(Float32List a, int w, int h) {
  var (l, t, r, b) = (w, h, 0, 0);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (a[y * w + x] < 0.04) continue;
      if (x < l) l = x;
      if (x >= r) r = x + 1;
      if (y < t) t = y;
      b = y + 1;
    }
  }
  return r - l < 8 || b - t < 8 ? null : (left: l, top: t, right: r, bottom: b);
}

/// 둘레 화소에 섞인 배경색 빼기 (블러 융합: Forte 2021 'Approximate Fast Foreground Colour Estimation').
Float32List _unmix(Uint8List rgba, Float32List a, int w, int h) {
  final n = w * h;
  final r = math.max(4, math.max(w, h) ~/ 90);
  final inv = Float32List(n);
  for (var i = 0; i < n; i++) {
    inv[i] = 1 - a[i];
  }
  final mA = boxMean(a, w, h, r);
  final mB = boxMean(inv, w, h, r);
  final out = Float32List(n * 3);
  final f = Float32List(n);
  final g = Float32List(n);
  for (var c = 0; c < 3; c++) {
    for (var i = 0; i < n; i++) {
      final v = rgba[i * 4 + c].toDouble();
      f[i] = v * a[i];
      g[i] = v * inv[i];
    }
    final mF = boxMean(f, w, h, r);
    final mG = boxMean(g, w, h, r);
    for (var i = 0; i < n; i++) {
      final k = a[i];
      final v = rgba[i * 4 + c].toDouble();
      if (k >= 0.999 || mA[i] < 1e-4) {
        out[i * 3 + c] = v;
        continue;
      }
      final front = mF[i] / mA[i];
      final back = mB[i] < 1e-4 ? front : mG[i] / mB[i];
      out[i * 3 + c] = (front + k * (v - k * front - (1 - k) * back)).clamp(0.0, 255.0);
    }
  }
  return out;
}

/// 조각에서 [r] 만큼 떨어진 데까지 1. 좁은 틈은 메우고(닫기) 둥글게.
Float32List _outline(Float32List a, int w, int h, double r) {
  final n = w * h;
  bool solid(int i) => a[i] > 0.35;
  final wide = distanceTo(w, h, solid);
  // 두 배로 넓혔다가 한 배 좁힌다 = 잔머리 사이 틈이 톱니로 안 남는다.
  final back = distanceTo(w, h, (i) => wide[i] > r * 2);
  final soft = boxMean(back, w, h, math.max(1, (r * 0.35).round()));
  final out = Float32List(n);
  for (var i = 0; i < n; i++) {
    out[i] = solid(i) ? 1 : (soft[i] - r + 0.5).clamp(0.0, 1.0);
  }
  _fillHoles(out, w, h, r * r * 64);
  return out;
}

/// 테두리에 둘러싸인 [most] 칸보다 작은 구멍을 메운다 (두 사람 사이의 콩알만 한 틈).
void _fillHoles(Float32List o, int w, int h, double most) {
  final seen = Uint8List(o.length);
  final stack = <int>[];
  for (var s = 0; s < o.length; s++) {
    if (seen[s] != 0 || o[s] >= 1) continue;
    final hole = <int>[];
    seen[s] = 1;
    stack.add(s);
    var open = false;
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      if (hole.length <= most) hole.add(i);
      final x = i % w;
      final y = i ~/ w;
      if (x == 0 || y == 0 || x == w - 1 || y == h - 1) {
        open = true;
        continue;
      }
      for (final j in [i - 1, i + 1, i - w, i + w]) {
        if (seen[j] == 0 && o[j] < 1) {
          seen[j] = 1;
          stack.add(j);
        }
      }
    }
    if (open || hole.length > most) continue;
    for (final i in hole) {
      o[i] = 1;
    }
  }
}

/// 밝은 말풍선 위에서도 흰 테두리가 보이게 하는 옅은 그림자.
Float32List _shadow(Float32List o, int w, int h, double r) {
  final down = (r * 0.35).round();
  final s = Float32List(w * h);
  for (var y = down; y < h; y++) {
    for (var x = 0; x < w; x++) {
      s[y * w + x] = o[(y - down) * w + x];
    }
  }
  final k = math.max(1, (r * 0.45).round());
  final soft = boxMean(boxMean(s, w, h, k), w, h, k);
  for (var i = 0; i < soft.length; i++) {
    soft[i] *= 0.28;
  }
  return soft;
}

/// 조각이 사진 끝에 닿아 잘린 쪽.
({bool left, bool top, bool right, bool bottom}) _cutSides(Float32List a, int w, int h) {
  bool many(int count, int Function(int) at) {
    var hit = 0;
    for (var i = 0; i < count; i++) {
      if (a[at(i)] > 0.5) hit++;
    }
    return hit > count * 0.02;
  }

  return (
    left: many(h, (y) => y * w),
    right: many(h, (y) => y * w + w - 1),
    top: many(w, (x) => x),
    bottom: many(w, (x) => (h - 1) * w + x),
  );
}

/// 칸마다 가장 가까운 [on] 칸까지의 거리 (Felzenszwalb·Huttenlocher 2012, 줄마다 한 번씩).
Float32List distanceTo(int w, int h, bool Function(int) on) {
  const far = 1e12;
  final d = Float64List(w * h);
  for (var i = 0; i < d.length; i++) {
    d[i] = on(i) ? 0 : far;
  }
  final long = math.max(w, h);
  final f = Float64List(long);
  final v = Int32List(long);
  final z = Float64List(long + 1);
  void line(int from, int step, int count) {
    for (var q = 0; q < count; q++) {
      f[q] = d[from + q * step];
    }
    var k = 0;
    v[0] = 0;
    z[0] = -far;
    z[1] = far;
    for (var q = 1; q < count; q++) {
      double cross() => ((f[q] + q * q) - (f[v[k]] + v[k] * v[k])) / (2 * q - 2 * v[k]);
      var s = cross();
      while (k > 0 && s <= z[k]) {
        k--;
        s = cross();
      }
      if (s <= z[k]) {
        v[0] = q;
        z[1] = far;
        k = 0;
        continue;
      }
      k++;
      v[k] = q;
      z[k] = s;
      z[k + 1] = far;
    }
    k = 0;
    for (var q = 0; q < count; q++) {
      while (z[k + 1] < q) {
        k++;
      }
      final x = q - v[k];
      d[from + q * step] = x * x + f[v[k]];
    }
  }

  for (var x = 0; x < w; x++) {
    line(x, w, h);
  }
  for (var y = 0; y < h; y++) {
    line(y * w, 1, w);
  }
  return Float32List.fromList([for (final x in d) math.sqrt(math.min(x, far))]);
}
