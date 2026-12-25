import 'dart:math' as math;
import 'dart:typed_data';

/// 사진 속 곧은 선 하나 (픽셀 자리).
typedef Segment = ({double x1, double y1, double x2, double y2});

/// 자동 수평: 사진 속 건물·난간·바다 선으로 얼마나 기울었는지 잰다 (ADR 0053).
///
/// 틀릴 바엔 모른다고 한다 — 애매한 사진은 엉뚱하게 20° 도 나온다(95장 실험,
/// docs/research/natural_five_2026-12-25.md ⑤). 그래서 세로선과 가로선이 같은 말을 하거나, 한쪽만 있으면
/// 원근으로는 설명이 안 될 만큼 뚜렷할 때(여러 곳의 세로선, 화면을 가로지르는 한 줄)만 답한다.
abstract final class Horizon {
  /// 이보다 많이 기운 건 일부러 그렇게 찍은 것으로 본다.
  static const limit = 8.0;

  /// 이 안이면 이미 반듯하다.
  static const level = 0.3;

  /// 분석용 그림 긴 변.
  static const longEdge = 640;

  /// 기운 각도 (° — 오른쪽이 내려갔으면 +). 믿을 만한 선이 없으면 null.
  static double? tiltOf(List<Segment> lines, int w, int h) {
    final size = math.max(w, h).toDouble();
    final across = <_Line>[];
    final upright = <_Line>[];
    for (final s in lines) {
      final dx = s.x2 - s.x1;
      final dy = s.y2 - s.y1;
      final length = math.sqrt(dx * dx + dy * dy);
      if (length < size * _shortest) continue;
      final deg = math.atan2(dy, dx) * 180 / math.pi;
      final off = (deg + 45) % 90 - 45;
      if (off.abs() > limit + 5) continue;
      final flat = ((deg + 45) % 180) < 90;
      final mx = (s.x1 + s.x2) / 2;
      final my = (s.y1 + s.y2) / 2;
      (flat ? across : upright).add((off: off, length: length / size, x: mx / size, y: my / size));
    }
    final a = _agree(across);
    final u = _agree(upright);
    final strongA = a != null && a.share >= 0.4 && a.total >= 0.8;
    final strongU = u != null && u.share >= 0.4 && u.total >= 0.8;
    double? tilt;
    if (strongA && strongU) {
      if ((a.off - u.off).abs() > _same) return null;
      tilt = (a.off * a.total + u.off * u.total) / (a.total + u.total);
    } else if (strongU && u.share >= 0.5 && u.total >= 1.2 && _places(u.lines) >= 3) {
      tilt = u.off;
    } else if (a != null && a.share >= 0.4 && _oneLine(a.lines, a.off) >= 0.5 * w / size) {
      // 가로선만 있으면 옆으로 멀어지는 길·진열대도 비스듬해 보인다 → 한 줄로 이어진 긴 선(수평선·난간)만.
      if (strongU || (u != null && u.total >= 0.5 && (u.off - a.off).abs() > _same)) return null;
      tilt = a.off;
    }
    if (tilt == null || tilt.abs() > limit) return null;
    return (tilt * 10).round() / 10;
  }

  /// 긴 변 대비 이보다 짧은 선은 안 본다.
  static const _shortest = 0.045;

  /// 세로와 가로가 이만큼까지 달라도 같은 말로 친다.
  static const _same = 1.2;

  /// 긴 선 하나가 표를 다 가져가지 않게.
  static double _weight(double length) => math.pow(math.min(length, 0.35), 1.3).toDouble();

  static ({double off, double share, double total, List<_Line> lines})? _agree(List<_Line> lines) {
    if (lines.length < 2) return null;
    var best = 0.0;
    var at = 0.0;
    for (var i = -130; i <= 130; i++) {
      final t = i / 10;
      var v = 0.0;
      for (final l in lines) {
        final d = (l.off - t) / 0.55;
        if (d.abs() < 4) v += math.exp(-0.5 * d * d) * _weight(l.length);
      }
      if (v > best) (best, at) = (v, t);
    }
    final near = [
      for (final l in lines)
        if ((l.off - at).abs() < 1.1) l,
    ];
    if (near.isEmpty) return null;
    double sum(Iterable<_Line> v, double Function(_Line) of) => v.fold(0, (s, l) => s + of(l));
    final w = sum(near, (l) => _weight(l.length));
    return (
      off: sum(near, (l) => l.off * _weight(l.length)) / w,
      share: w / sum(lines, (l) => _weight(l.length)),
      total: sum(near, (l) => l.length),
      lines: near,
    );
  }

  /// 세로선이 몇 군데에 떨어져 있는가 (한 기둥의 양 끝은 한 군데).
  static int _places(List<_Line> lines) {
    final xs = [for (final l in lines) l.x]..sort();
    var n = 0;
    var last = double.negativeInfinity;
    for (final x in xs) {
      if (x - last > 0.06) {
        n++;
        last = x;
      }
    }
    return n;
  }

  /// 같은 높이에 한 줄로 놓인 선들의 길이 합 가운데 가장 긴 것.
  static double _oneLine(List<_Line> lines, double off) {
    final t = math.tan(off * math.pi / 180);
    final at = [for (final l in lines) (y: l.y - l.x * t, length: l.length)];
    var best = 0.0;
    for (final a in at) {
      var sum = 0.0;
      for (final b in at) {
        if ((a.y - b.y).abs() < 0.006) sum += b.length;
      }
      best = math.max(best, sum);
    }
    return best;
  }

  /// 곧은 선 찾기: 밝기가 바뀌는 방향이 같은 이웃 화소끼리 묶어 길쭉한 덩어리만 남긴다.
  /// [rgba] 는 바로 세운 사진 ([w]×[h]).
  static List<Segment> linesIn(Uint8List rgba, int w, int h) {
    if (w < 32 || h < 32 || rgba.length < w * h * 4) return const [];
    final g = _smooth(_luma(rgba, w, h), w, h);
    final n = w * h;
    final mag = Float32List(n);
    final dir = Float32List(n);
    var top = 0.0;
    for (var y = 0; y < h - 1; y++) {
      for (var x = 0; x < w - 1; x++) {
        final i = y * w + x;
        final a = g[i + w + 1] - g[i];
        final b = g[i + 1] - g[i + w];
        final gx = (a + b) / 2;
        final gy = (a - b) / 2;
        final m = math.sqrt(gx * gx + gy * gy);
        if (m < _edge) continue;
        mag[i] = m;
        dir[i] = math.atan2(gx, -gy);
        if (m > top) top = m;
      }
    }
    if (top == 0) return const [];
    // 또렷한 화소부터 (통에 나눠 담아 줄 세우기).
    const buckets = 512;
    final head = Int32List(buckets)..fillRange(0, buckets, -1);
    final next = Int32List(n);
    for (var i = n - 1; i >= 0; i--) {
      if (mag[i] == 0) continue;
      final b = math.min(buckets - 1, (mag[i] / top * buckets).floor());
      next[i] = head[b];
      head[b] = i;
    }
    final used = Uint8List(n);
    final group = Int32List(n);
    final out = <Segment>[];
    final shortest = math.max(w, h) * _shortest;
    for (var b = buckets - 1; b >= 0; b--) {
      for (var seed = head[b]; seed >= 0; seed = next[seed]) {
        if (used[seed] != 0) continue;
        final count = _grow(seed, w, h, mag, dir, used, group);
        if (count < shortest) continue;
        final s = _fit(group, count, w, mag);
        if (s != null) out.add(s);
      }
    }
    return out;
  }

  /// 이만큼은 바뀌어야 선으로 친다 (0~255 밝기).
  static const _edge = 5.2;
  static const double _near = 22.5 * math.pi / 180;

  static Float32List _luma(Uint8List p, int w, int h) {
    final out = Float32List(w * h);
    for (var i = 0, k = 0; i < out.length; i++, k += 4) {
      out[i] = p[k] * 0.299 + p[k + 1] * 0.587 + p[k + 2] * 0.114;
    }
    return out;
  }

  /// 잔 알갱이와 계단만 없앨 만큼 흐리기 (σ ≈ 0.75).
  static Float32List _smooth(Float32List s, int w, int h) {
    const k0 = 0.5196;
    const k1 = 0.2136;
    const k2 = 0.0148;
    final a = Float32List(s.length);
    final b = Float32List(s.length);
    for (var y = 0; y < h; y++) {
      final r = y * w;
      for (var x = 0; x < w; x++) {
        a[r + x] =
            s[r + x] * k0 +
            (s[r + math.max(0, x - 1)] + s[r + math.min(w - 1, x + 1)]) * k1 +
            (s[r + math.max(0, x - 2)] + s[r + math.min(w - 1, x + 2)]) * k2 * 1.8;
      }
    }
    for (var y = 0; y < h; y++) {
      final u = math.max(0, y - 1) * w;
      final d = math.min(h - 1, y + 1) * w;
      final uu = math.max(0, y - 2) * w;
      final dd = math.min(h - 1, y + 2) * w;
      for (var x = 0; x < w; x++) {
        b[y * w + x] =
            a[y * w + x] * k0 + (a[u + x] + a[d + x]) * k1 + (a[uu + x] + a[dd + x]) * k2 * 1.8;
      }
    }
    return b;
  }

  static int _grow(
    int seed,
    int w,
    int h,
    Float32List mag,
    Float32List dir,
    Uint8List used,
    Int32List group,
  ) {
    var sx = math.cos(dir[seed]);
    var sy = math.sin(dir[seed]);
    var angle = dir[seed];
    group[0] = seed;
    used[seed] = 1;
    var count = 1;
    for (var i = 0; i < count; i++) {
      final p = group[i];
      final px = p % w;
      final py = p ~/ w;
      for (var y = math.max(0, py - 1); y <= math.min(h - 1, py + 1); y++) {
        for (var x = math.max(0, px - 1); x <= math.min(w - 1, px + 1); x++) {
          final q = y * w + x;
          if (used[q] != 0 || mag[q] == 0) continue;
          var d = (dir[q] - angle).abs();
          if (d > math.pi) d = 2 * math.pi - d;
          if (d > _near) continue;
          used[q] = 1;
          group[count++] = q;
          sx += math.cos(dir[q]);
          sy += math.sin(dir[q]);
          angle = math.atan2(sy, sx);
        }
      }
    }
    return count;
  }

  /// 묶음을 선 하나로: 또렷한 만큼 무게를 준 가운데와 긴 방향. 굽거나 뭉툭하면 null.
  static Segment? _fit(Int32List group, int count, int w, Float32List mag) {
    var (sum, cx, cy) = (0.0, 0.0, 0.0);
    for (var i = 0; i < count; i++) {
      final p = group[i];
      final m = mag[p];
      sum += m;
      cx += m * (p % w);
      cy += m * (p ~/ w);
    }
    cx /= sum;
    cy /= sum;
    var (xx, yy, xy) = (0.0, 0.0, 0.0);
    for (var i = 0; i < count; i++) {
      final p = group[i];
      final m = mag[p];
      final dx = p % w - cx;
      final dy = p ~/ w - cy;
      xx += m * dx * dx;
      yy += m * dy * dy;
      xy += m * dx * dy;
    }
    final t = 0.5 * math.atan2(2 * xy, xx - yy);
    final ux = math.cos(t);
    final uy = math.sin(t);
    var (lo, hi, wl, wh) = (0.0, 0.0, 0.0, 0.0);
    for (var i = 0; i < count; i++) {
      final p = group[i];
      final dx = p % w - cx;
      final dy = p ~/ w - cy;
      final along = dx * ux + dy * uy;
      final side = dy * ux - dx * uy;
      lo = math.min(lo, along);
      hi = math.max(hi, along);
      wl = math.min(wl, side);
      wh = math.max(wh, side);
    }
    final length = hi - lo;
    final width = wh - wl + 1;
    if (length < 8 || width > length * 0.25) return null;
    // 굽은 선은 네모 안이 듬성듬성하다.
    if (count / (length * width) < 0.55) return null;
    return (x1: cx + ux * lo, y1: cy + uy * lo, x2: cx + ux * hi, y2: cy + uy * hi);
  }
}

typedef _Line = ({double off, double length, double x, double y});
