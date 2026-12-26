import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/mesh_data.dart';

/// 효과 값(JSON)을 읽는 도우미와 얼굴 위 자리 계산 (ADR 0062). 여기에 효과 이름을 아는 코드는 없다.

typedef Json = Map<String, Object?>;

double numOf(Object? v, double or) => v is num ? v.toDouble() : or;
List<double> numsOf(Object? v, List<double> or) => switch (v) {
  final num n => [n.toDouble()],
  final List<Object?> l => [for (final x in l) numOf(x, 0)],
  _ => or,
};
List<int> idsOf(Object? v) => [
  if (v is List<Object?>)
    for (final x in v)
      if (x is int && x >= 0 && x < 468) x,
];
List<Json> listOf(Object? v) => [
  if (v is List<Object?>)
    for (final x in v)
      if (x is Json) x,
];

/// '#RRGGBB' · 'RRGGBB' · '#AARRGGBB'.
Color colorOf(Object? v, [Color or = const Color(0xFFFFFFFF)]) {
  if (v is! String) return or;
  final h = v.replaceFirst('#', '');
  final x = int.tryParse(h, radix: 16);
  if (x == null) return or;
  return Color(h.length == 8 ? x : 0xFF000000 | x);
}

List<Color> colorsOf(Object? v) => [
  if (v is List<Object?>)
    for (final x in v) colorOf(x),
];

double smoothstep(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double hash(int x, int y, int s) {
  final v = math.sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// 부드러운 얼룩 0~1 (손으로 바른 듯 몰리는 곳과 성긴 곳).
double noise(double x, double y, int s) {
  final ix = x.floor();
  final iy = y.floor();
  final fx = x - ix;
  final fy = y - iy;
  final u = fx * fx * (3 - 2 * fx);
  final v = fy * fy * (3 - 2 * fy);
  final a = hash(ix, iy, s);
  final b = hash(ix + 1, iy, s);
  final c = hash(ix, iy + 1, s);
  final d = hash(ix + 1, iy + 1, s);
  return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v;
}

typedef V3 = (double, double, double);
V3 add3(V3 a, V3 b, [double k = 1]) => (a.$1 + b.$1 * k, a.$2 + b.$2 * k, a.$3 + b.$3 * k);
double dot3(V3 a, V3 b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
V3 cross3(V3 a, V3 b) =>
    (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);
V3 unit3(V3 a) {
  final l = math.sqrt(dot3(a, a)) + 1e-9;
  return (a.$1 / l, a.$2 / l, a.$3 / l);
}

V3 canonAt(int i) => (meshCanon[i * 3], meshCanon[i * 3 + 1], meshCanon[i * 3 + 2]);

/// 얼굴 위의 자리 하나: 점들을 잇는 선 + 굵기, 점들로 둘러싼 안쪽, 또는 얼굴 전체. 기준 얼굴에서 재고,
/// 왼쪽만 적으면 오른쪽도 같다.
class Spot {
  new(Json j)
    : _side = j['side'] as String?,
      _amount = numOf(j['a'], 1),
      _line = [for (final i in idsOf(j['line'])) canonAt(i)],
      _r = numsOf(j['r'], const [0.1]),
      _soft = numOf(j['soft'], 1),
      _off = switch (numsOf(j['off'], const [0, 0])) {
        [final x, final y, ...] => (x, y),
        _ => (0, 0),
      },
      _poly = [for (final i in idsOf(j['poly'])) Offset(meshCanon[i * 3], meshCanon[i * 3 + 1])],
      _grow = numOf(j['grow'], 0),
      _all = j['all'] == true;

  final String? _side;
  final double _amount;
  final double _soft;
  final double _grow;
  final List<V3> _line;
  final List<double> _r;
  final (double, double) _off;
  final List<Offset> _poly;
  final bool _all;

  double _inside(double x, double y) {
    var inside = false;
    var near = 1e9;
    for (var i = 0, j = _poly.length - 1; i < _poly.length; j = i++) {
      final a = _poly[i];
      final b = _poly[j];
      if ((a.dy > y) != (b.dy > y) && x < (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy) + a.dx) {
        inside = !inside;
      }
      final ab = b - a;
      final q = Offset(x, y) - a;
      final k = ((q.dx * ab.dx + q.dy * ab.dy) / (ab.distanceSquared + 1e-9)).clamp(0.0, 1.0);
      near = math.min(near, (q - ab * k).distance);
    }
    return smoothstep(-0.012, 0.012, (inside ? near : -near) + _grow);
  }

  /// 기준 얼굴의 [p] 가 이 자리에 얼마나 드나 (0~).
  double at(V3 p) {
    if (_side == 'L' && p.$1 > 0 || _side == 'R' && p.$1 < 0) return 0;
    if (_all) return _amount;
    if (_poly.isNotEmpty) {
      return _inside(_poly.every((q) => q.dx <= 0.02) ? -p.$1.abs() : p.$1, p.$2) * _amount;
    }
    if (_line.isEmpty) return 0;
    final q = (-p.$1.abs() - _off.$1, p.$2 - _off.$2, p.$3);
    var best = 0.0;
    final parts = math.max(1, _line.length - 1);
    for (var i = 0; i < parts; i++) {
      final a = _line[i];
      final b = _line[math.min(i + 1, _line.length - 1)];
      final ab = add3(b, a, -1);
      final aq = add3(q, a, -1);
      final k = (dot3(aq, ab) / (dot3(ab, ab) + 1e-9)).clamp(0.0, 1.0);
      final far = add3(aq, ab, -k);
      final d = math.sqrt(dot3(far, far));
      final s = (i + k) / parts * (_r.length - 1);
      final j = s.floor().clamp(0, _r.length - 1);
      final j1 = math.min(j + 1, _r.length - 1);
      final rad = _r[j] + (_r[j1] - _r[j]) * (s - j);
      if (rad > 0) best = math.max(best, 1 - smoothstep(1 - _soft, 1, d / rad));
    }
    return best * _amount;
  }
}

/// 우리 그림 글(M L Q C Z, 절대 좌표만) → 길.
Path pathOf(String d) {
  final t = RegExp(r'[MLQCZ]|-?\d*\.?\d+(?:e-?\d+)?').allMatches(d).map((m) => m[0]!).toList();
  final p = Path();
  var i = 0;
  var c = 'M';
  double n() => i < t.length ? double.tryParse(t[i++]) ?? 0 : 0;
  while (i < t.length) {
    if ('MLQCZ'.contains(t[i])) {
      c = t[i++];
      if (c == 'Z') {
        p.close();
        continue;
      }
    }
    switch (c) {
      case 'M':
        p.moveTo(n(), n());
        c = 'L';
      case 'L':
        p.lineTo(n(), n());
      case 'Q':
        p.quadraticBezierTo(n(), n(), n(), n());
      case 'C':
        p.cubicTo(n(), n(), n(), n(), n(), n());
      default:
        i++;
    }
  }
  return p;
}

/// 가로·세로 배율과 옮김만 있는 그리기 행렬.
Float64List affine(double a, double b, double c, double d, double tx, double ty) =>
    Float64List.fromList([a, b, 0, 0, c, d, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1]);
