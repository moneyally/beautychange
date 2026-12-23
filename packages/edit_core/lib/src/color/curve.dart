import 'dart:math' as math;

/// 곡선(`adjust.curve`) 값 (설계서 19장 색 도구).
///
/// 저장 모양: `{"rgb": [[x, y], …], "r": […], "g": […], "b": […]}` — x·y 는 0~255 정수, 채널은 있는 것만.
/// 정규화 = 숫자만 남기고 0~255 로 자름 → x 순서로 정렬 → 같은 x 는 뒤 것 → [maxPoints] 개까지 → 2개 미만이거나
/// 곧은 선(0,0)-(255,255)이면 그 채널을 뺀다. 다 빠지면 null (= 곡선 없음). 해시가 같은 모양에서 같게.
abstract final class ToneCurve {
  static const channels = ['rgb', 'r', 'g', 'b'];

  /// 한 채널의 점 수 상한 (양 끝 포함).
  static const maxPoints = 10;

  /// 이웃한 두 점의 x 가 이만큼은 떨어져 있어야 한다 (곡선이 서는 것 막기).
  static const minGap = 4;

  static Map<String, List<List<int>>>? normalize(Object? value) {
    if (value is! Map) return null;
    final out = <String, List<List<int>>>{};
    for (final ch in channels) {
      final pts = _points(value[ch]);
      if (pts != null) out[ch] = pts;
    }
    return out.isEmpty ? null : out;
  }

  static List<List<int>>? _points(Object? raw) {
    if (raw is! List) return null;
    final byX = <int, int>{};
    for (final p in raw) {
      if (p is! List || p.length != 2) continue;
      final x = p[0];
      final y = p[1];
      if (x is! num || y is! num || !x.isFinite || !y.isFinite) continue;
      byX[x.round().clamp(0, 255)] = y.round().clamp(0, 255);
    }
    final xs = byX.keys.toList()..sort();
    final kept = <List<int>>[];
    for (final x in xs) {
      if (kept.isNotEmpty && x - kept.last[0] < minGap) continue;
      kept.add([x, byX[x]!]);
      if (kept.length == maxPoints) break;
    }
    if (kept.length < 2) return null;
    if (kept.length == 2 &&
        kept[0][0] == 0 &&
        kept[0][1] == 0 &&
        kept[1][0] == 255 &&
        kept[1][1] == 255) {
      return null;
    }
    return kept;
  }

  /// 점들을 지나는 단조 3차 곡선(Fritsch–Carlson)을 256칸으로 (0~1). 첫 점 왼쪽·끝 점 오른쪽은 그 점의 높이 그대로.
  /// 점이 오르거나 내리기만 하면 곡선도 넘치지 않는다 (사진에 줄무늬가 안 생기게).
  static List<double> table(List<List<int>> pts) {
    final n = pts.length;
    final x = [for (final p in pts) p[0].toDouble()];
    final y = [for (final p in pts) p[1] / 255.0];
    final d = [for (var k = 0; k < n - 1; k++) (y[k + 1] - y[k]) / (x[k + 1] - x[k])];
    final m = List<double>.filled(n, 0);
    m[0] = d[0];
    m[n - 1] = d[n - 2];
    for (var k = 1; k < n - 1; k++) {
      m[k] = d[k - 1] * d[k] <= 0 ? 0 : (d[k - 1] + d[k]) / 2;
    }
    for (var k = 0; k < n - 1; k++) {
      if (d[k] == 0) {
        m[k] = 0;
        m[k + 1] = 0;
        continue;
      }
      final a = m[k] / d[k];
      final b = m[k + 1] / d[k];
      final s = a * a + b * b;
      if (s > 9) {
        final t = 3 / math.sqrt(s);
        m[k] = t * a * d[k];
        m[k + 1] = t * b * d[k];
      }
    }
    final out = List<double>.filled(256, 0);
    var seg = 0;
    for (var i = 0; i < 256; i++) {
      final v = i.toDouble();
      if (v <= x[0]) {
        out[i] = y[0];
        continue;
      }
      if (v >= x[n - 1]) {
        out[i] = y[n - 1];
        continue;
      }
      while (v > x[seg + 1]) {
        seg++;
      }
      final h = x[seg + 1] - x[seg];
      final t = (v - x[seg]) / h;
      final t2 = t * t;
      final t3 = t2 * t;
      out[i] =
          ((2 * t3 - 3 * t2 + 1) * y[seg] +
                  (t3 - 2 * t2 + t) * h * m[seg] +
                  (-2 * t3 + 3 * t2) * y[seg + 1] +
                  (t3 - t2) * h * m[seg + 1])
              .clamp(0.0, 1.0);
    }
    return out;
  }

  /// 채널별 256칸 표 (r, g, b). 채널 곡선을 먼저, 그다음 전체(rgb) 곡선 — 사진 앱들이 쓰는 순서.
  /// 곡선이 없으면 null.
  static (List<double>, List<double>, List<double>)? tables(Map<String, Object?>? curve) {
    final c = normalize(curve);
    if (c == null) return null;
    final master = c['rgb'] == null ? null : table(c['rgb']!);
    List<double> one(String ch) {
      final own = c[ch] == null ? null : table(c[ch]!);
      return [for (var i = 0; i < 256; i++) _through(master, _through(own, i / 255.0))];
    }

    return (one('r'), one('g'), one('b'));
  }

  /// 256칸 표에서 [v](0~1) 자리 값 — 칸 사이는 곧게 이음 (셰이더 텍스처의 선형 읽기와 같은 식).
  static double lookup(List<double> t, double v) {
    final p = v.clamp(0.0, 1.0) * 255;
    final i = p.floor().clamp(0, 254);
    final f = p - i;
    return t[i] + (t[i + 1] - t[i]) * f;
  }

  static double _through(List<double>? t, double v) => t == null ? v : lookup(t, v);
}

/// 색상별 조정(`adjust.hsl`) 값: 8색 띠마다 [색상, 채도, 밝기] (-100~100 정수). 0 인 띠는 뺀다, 다 빠지면 null.
abstract final class Hsl8 {
  static const bands = ['red', 'orange', 'yellow', 'green', 'aqua', 'blue', 'purple', 'magenta'];

  static Map<String, List<int>>? normalize(Object? value) {
    if (value is! Map) return null;
    final out = <String, List<int>>{};
    for (final b in bands) {
      final v = value[b];
      if (v is! List || v.length != 3) continue;
      final hsl = [for (final x in v) _unit(x)];
      if (hsl.any((x) => x != 0)) out[b] = hsl;
    }
    return out.isEmpty ? null : out;
  }

  static int _unit(Object? x) => x is num && x.isFinite ? x.round().clamp(-100, 100) : 0;
}
