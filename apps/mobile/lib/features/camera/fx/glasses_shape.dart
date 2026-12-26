import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';

/// 안경 재질. 순서 = 빛 구슬 그림(`assets/fx/matcaps.png`)과는 [GlassesModel] 이 잇는다.
enum GlassesMaterial { metal, body, lens }

/// 삼각형 묶음 하나. 단위 = 눈 사이, y 위로, z 카메라 쪽.
class GlassesPart {
  new(this.material, this.at, this.normal, this.index, {this.color, this.arm = 0});

  final GlassesMaterial material;
  final Float32List at;
  final Float32List normal;
  final Uint16List index;

  /// 점마다 색 (없으면 재질 색). 알 = 뒤에 곱하는 색.
  final Int32List? color;

  /// 다리면 어느 쪽인지 (−1·1), 아니면 0.
  final int arm;
}

/// 값 → 3D 안경 (ADR 0062). 모양 이름을 아는 코드는 없다: 알 모양(w·h·sq·pts·heart), 테 종류(kind), 굵기, 색.
class GlassesModel {
  new(Json j)
    : kind = GlassesKind.values.asNameMap()[j['kind']] ?? GlassesKind.full,
      metal = colorOf(j['metal'], const Color(0xFFD8A85C)),
      body = colorOf(j['body'], const Color(0xFF15100D)),
      bodyShine = numOf(j['bodyEnv'], 0.42) / 0.42,
      clear = numOf(j['clear'], 0).clamp(0, 1),
      shine = numOf(j['shine'], 0.5).clamp(0, 1),
      y = numOf(j['y'], 0),
      z = numOf(j['z'], 0.25),
      tortoise = switch (colorsOf(j['tort'])) {
        [final a, final b, ...] => (a, b),
        _ => null,
      } {
    _build(j);
  }

  final GlassesKind kind;
  final Color metal;
  final Color body;

  /// 뿔테 광택의 세기 (1 = 보통).
  final double bodyShine;

  /// 뿔테가 비치는 정도 0~1 (투명 뿔테). 쇠테에는 안 먹는다. 앞을 보는 면은 비치고 옆으로 꺾이는 면은 진하다.
  final double clear;

  /// 알에 비친 창의 세기.
  final double shine;

  /// 코 위에 놓이는 자리.
  final double y;
  final double z;

  /// 호피 (밝은 색, 짙은 색).
  final (Color, Color)? tortoise;

  final List<GlassesPart> parts = [];

  int get triangles => parts.fold(0, (n, p) => n + p.index.length ~/ 3);

  /// 얼굴을 감싸는 휨.
  static double _wrap(double x) => -0.05 * x * x;

  void _build(Json j) {
    final brow = kind == GlassesKind.browline;
    final acetate = kind == GlassesKind.acetate;
    final w = numOf(j['w'], 0.9);
    final h = numOf(j['h'], 0.84);
    final gap = numOf(j['gap'], 1.27);
    final rim = numOf(j['rim'], brow ? 0.0135 : 0.016);
    final depth = numOf(j['depth'], 0.05);
    final lens = brow ? _browRim : _lensPoints(j, w, h, gap);
    final loop = _Curve(lens, closed: true).even(72);
    final inner = lens.map((p) => p.dx).reduce(math.max);
    final outer = lens.map((p) => p.dx).reduce(math.min);
    for (final s in const [1, -1]) {
      _lens(loop, j, s);
      if (acetate) {
        final thick = numOf(j['thick'], 0.05);
        final c = loop.reduce((a, b) => a + b) / loop.length.toDouble();
        final top = numOf(j['browUp'], 0.35);
        final out = [
          for (final p in loop)
            p + (p - c) / (p - c).distance * (thick * (1 + (p.dy > c.dy ? top : 0))),
        ];
        _ring(out, loop, depth, s);
      } else if (j['rimless'] == true) {
        _tube(
          [for (final p in loop) (p.dx, p.dy, 0.0)],
          0.008,
          0.008,
          s,
          GlassesMaterial.body,
          closed: true,
          color: colorOf(j['edge'], colorOf(j['tint'])).withValues(alpha: 0.85),
        );
        for (final x in [inner - 0.05, outer + 0.05]) {
          _ball((x, h * 0.12, _wrap(x) + 0.02), 0.018, 0.018, 0.011, s, GlassesMaterial.metal);
        }
      } else if (brow) {
        _tube(
          [for (final p in _Curve(_browRimLow).even(56)) (p.dx, p.dy, 0.0)],
          rim,
          rim,
          s,
          GlassesMaterial.metal,
        );
      } else {
        _tube(
          [for (final p in loop) (p.dx, p.dy, 0.0)],
          rim,
          rim,
          s,
          GlassesMaterial.metal,
          closed: true,
        );
      }
      if (brow) {
        _plate(_Curve(_browTop, closed: true).even(110), 0.03, -0.02, 0.006, 0.012, s);
        _rod((-1.262, 0.215, 0.045 + _wrap(-1.262)), 0.037, 0.0125, 0.6, s, GlassesMaterial.metal);
      }
      _studs(j, loop, acetate ? depth / 2 + 0.022 : 0.015, acetate, s);
      _arm(
        j,
        brow ? -1.285 : outer - (acetate ? 0.07 : 0),
        brow ? 0.2 : numOf(j['armY'], h * 0.2),
        s,
      );
      if (!acetate && !brow) {
        _ball(
          (outer + 0.01, numOf(j['armY'], h * 0.2), _wrap(outer) - 0.01),
          0.026,
          0.026,
          0.026,
          s,
          GlassesMaterial.metal,
        );
      }
    }
    _bridge(j, inner, h, rim, depth);
  }

  /// 알이 색유리 판처럼 덮나 (아니면 뒤에 곱한다).
  bool get covers => kind == GlassesKind.browline;

  /// 빛의 양으로 섞기 (화면 값으로 섞으면 칙칙하고 진해진다).
  static Color _mix(Color a, Color b, double t) {
    double m(double x, double y) =>
        math.pow(math.pow(x, 2.2) * (1 - t) + math.pow(y, 2.2) * t, 1 / 2.2).toDouble();
    return Color.from(alpha: 1, red: m(a.r, b.r), green: m(a.g, b.g), blue: m(a.b, b.b));
  }

  static List<Offset> _lensPoints(Json j, double w, double h, double gap) {
    if (j['pts'] case final List<Object?> pts when pts.length > 3) {
      return [
        for (final p in pts)
          if (numsOf(p, const []) case [final x, final y, ...])
            Offset(x * w / 2 - gap / 2, y * h / 2),
      ];
    }
    if (j['shape'] == 'heart') {
      return [
        for (var i = 0; i < 44; i++)
          if (i / 44 * 2 * math.pi case final a)
            Offset(
              16 * math.pow(math.sin(a), 3) / 33 * w - gap / 2,
              (13 * math.cos(a) -
                      5 * math.cos(2 * a) -
                      2 * math.cos(3 * a) -
                      math.cos(4 * a) +
                      2.5) /
                  29 *
                  h,
            ),
      ];
    }
    final sq = numOf(j['sq'], 2.1);
    double bow(double v) => v.sign * math.pow(v.abs(), 2 / sq);
    return [
      for (var i = 0; i < 40; i++)
        if (i / 40 * 2 * math.pi case final a)
          Offset(bow(math.cos(a)) * w / 2 - gap / 2, bow(math.sin(a)) * h / 2),
    ];
  }

  /// 볼록한 알: 가운데가 앞으로 나와야 비친 빛이 휘어 유리로 보인다 (평평하면 색종이).
  void _lens(List<Offset> loop, Json j, int side) {
    const rings = 7;
    const reach = 0.75;
    final bulge = numOf(j['bulge'], 0.16);
    final c = loop.reduce((a, b) => a + b) / loop.length.toDouble();
    final n = loop.length;
    final top = colorOf(j['tint']);
    final bottom = colorOf(j['tint2'], top);
    final strength = numOf(j['tintA'], 0.07);
    final fade = numOf(j['fade'], 0);
    final ys = loop.map((p) => p.dy);
    final (lo, hi) = (ys.reduce(math.min), ys.reduce(math.max));
    final m = _Mesh();
    for (var r = 0; r <= rings; r++) {
      for (var k = 0; k < (r == 0 ? 1 : n); k++) {
        final p = c + (loop[k] - c) * (r / rings);
        final d = p - c;
        final f = (p.dy - lo) / (hi - lo);
        final glass = _mix(bottom, top, smoothstep(0.05, 0.95, f));
        final a = strength * (1 - fade * (1 - f));
        // 반테의 알은 색유리 판을 덧댄 것처럼 덮고, 나머지는 뒤가 비치는 색으로 곱한다.
        final color = covers ? glass.withValues(alpha: a) : _mix(const Color(0xFFFFFFFF), glass, a);
        m.add(
          (p.dx, p.dy, 0.012 - bulge * d.distanceSquared / (reach * reach)),
          unit3((2 * bulge * d.dx / (reach * reach), 2 * bulge * d.dy / (reach * reach), 1)),
          color,
        );
      }
    }
    for (var k = 0; k < n; k++) {
      final k1 = (k + 1) % n;
      m.tri(0, 1 + k, 1 + k1);
      for (var r = 1; r < rings; r++) {
        final a = 1 + (r - 1) * n;
        m.quad(a + k, a + n + k, a + n + k1, a + k1);
      }
    }
    parts.add(m.part(GlassesMaterial.lens, side, bend: true, colored: true));
  }

  /// 뿔테 앞면: 바깥 선과 안쪽 선 사이 + 둥글린 모서리 + 옆면.
  void _ring(List<Offset> out, List<Offset> inn, double depth, int side) {
    const bevel = 0.02;
    final m = _Mesh();
    final n = out.length;
    final z = depth / 2;
    final no = _outward(out);
    final ni = [for (final v in _outward(inn)) -v];
    const steps = 4;
    int edge(List<Offset> line, List<Offset> dir) {
      final first = m.count;
      for (var s = 0; s <= steps + 1; s++) {
        final a = math.min(s, steps) / steps * math.pi / 2;
        for (var k = 0; k < n; k++) {
          final p = line[k] + dir[k] * (bevel * math.sin(a));
          m.add(
            (p.dx, p.dy, s > steps ? -z : z + bevel * math.cos(a)),
            (dir[k].dx * math.sin(a), dir[k].dy * math.sin(a), math.cos(a)),
          );
        }
      }
      return first;
    }

    final a = edge(out, no);
    final b = edge(inn, ni);
    for (var k = 0; k < n; k++) {
      final k1 = (k + 1) % n;
      m.quad(a + k, a + k1, b + k1, b + k);
      for (var s = 0; s <= steps; s++) {
        final (r0, r1) = (s * n, (s + 1) * n);
        m
          ..quad(a + r0 + k, a + r0 + k1, a + r1 + k1, a + r1 + k)
          ..quad(b + r0 + k, b + r0 + k1, b + r1 + k1, b + r1 + k);
      }
    }
    parts.add(m.part(GlassesMaterial.body, side, bend: true));
  }

  /// 속이 찬 판 (반테의 눈썹). z = [back] ~ [back]+[thick], 모서리는 [size]·[lift] 만큼 둥글게.
  void _plate(List<Offset> line, double thick, double back, double size, double lift, int side) {
    final m = _Mesh();
    final n = line.length;
    final dir = _outward(line);
    final z = back + thick;
    const steps = 3;
    for (var s = 0; s <= steps + 1; s++) {
      final a = math.min(s, steps) / steps * math.pi / 2;
      for (var k = 0; k < n; k++) {
        final p = line[k] + dir[k] * (size * math.sin(a));
        m.add(
          (p.dx, p.dy, s > steps ? back : z + lift * math.cos(a)),
          (dir[k].dx * math.sin(a), dir[k].dy * math.sin(a), math.cos(a)),
        );
      }
    }
    for (final (a, b, c) in _fill(line)) {
      m.tri(a, b, c);
    }
    for (var k = 0; k < n; k++) {
      final k1 = (k + 1) % n;
      for (var s = 0; s <= steps; s++) {
        m.quad(s * n + k, s * n + k1, (s + 1) * n + k1, (s + 1) * n + k);
      }
    }
    parts.add(m.part(GlassesMaterial.body, side, bend: true));
  }

  /// 선을 따라가는 둥근 대. [rx] = 옆 굵기, [ry] = 위아래 굵기.
  void _tube(
    List<V3> line,
    double rx,
    double ry,
    int side,
    GlassesMaterial material, {
    bool closed = false,
    bool bend = true,
    Color? color,
    int arm = 0,
  }) {
    const around = 8;
    final m = _Mesh();
    final n = line.length;
    for (var i = 0; i < n; i++) {
      final before = line[closed ? (i - 1 + n) % n : math.max(i - 1, 0)];
      final after = line[closed ? (i + 1) % n : math.min(i + 1, n - 1)];
      final t = unit3(add3(after, before, -1));
      // 대를 도는 두 축: 앞면에 놓인 고리는 (바깥, 앞), 뒤로 뻗는 다리는 (옆, 위).
      final up = arm == 0 ? (0.0, 0.0, 1.0) : (0.0, 1.0, 0.0);
      final b = unit3(cross3(t, up));
      final u = unit3(cross3(b, t));
      for (var k = 0; k < around; k++) {
        final a = k / around * 2 * math.pi;
        final (ca, sa) = (math.cos(a), math.sin(a));
        final d = add3((b.$1 * ca, b.$2 * ca, b.$3 * ca), u, sa);
        final e = add3((b.$1 * ca * rx, b.$2 * ca * rx, b.$3 * ca * rx), u, sa * ry);
        m.add(add3(line[i], e), d, color);
      }
    }
    for (var i = 0; i < (closed ? n : n - 1); i++) {
      for (var k = 0; k < around; k++) {
        final (a, b) = (i * around, (i + 1) % n * around);
        final k1 = (k + 1) % around;
        m.quad(a + k, a + k1, b + k1, b + k);
      }
    }
    parts.add(m.part(material, side, bend: bend, colored: color != null, arm: arm));
  }

  /// 납작한 공 (나사·큐빅·경첩).
  void _ball(
    V3 c,
    double rx,
    double ry,
    double rz,
    int side,
    GlassesMaterial material, {
    Color? color,
    bool facets = false,
  }) {
    final m = _Mesh();
    final around = facets ? 7 : 10;
    const up = 4;
    for (var i = 0; i <= up; i++) {
      final a = i / up * math.pi / 2;
      for (var k = 0; k < around; k++) {
        final b = k / around * 2 * math.pi;
        final d = (math.cos(b) * math.sin(a), math.sin(b) * math.sin(a), math.cos(a));
        final tilt = facets ? hash(i, k, 3) * 0.9 - 0.45 : 0.0;
        m.add(
          (c.$1 + d.$1 * rx, c.$2 + d.$2 * ry, c.$3 + d.$3 * rz),
          unit3((d.$1 / rx * rz + tilt, d.$2 / ry * rz - tilt, d.$3)),
          color,
        );
      }
    }
    for (var i = 0; i < up; i++) {
      for (var k = 0; k < around; k++) {
        final k1 = (k + 1) % around;
        m.quad(i * around + k, (i + 1) * around + k, (i + 1) * around + k1, i * around + k1);
      }
    }
    parts.add(m.part(material, side, colored: color != null));
  }

  /// 가로로 누운 막대 (앞뒤로 [flat] 만큼 눌린 원통, 양 끝은 둥글게).
  void _rod(V3 c, double half, double r, double flat, int side, GlassesMaterial material) {
    final m = _Mesh();
    const around = 10;
    const cuts = [
      (-1.0, 0.0, -1.0),
      (-1.0, 0.75, -0.6),
      (-0.9, 1.0, 0.0),
      (0.9, 1.0, 0.0),
      (1.0, 0.75, 0.6),
      (1.0, 0.0, 1.0),
    ];
    for (final (x, k, nx) in cuts) {
      for (var i = 0; i < around; i++) {
        final a = i / around * 2 * math.pi;
        m.add((
          c.$1 + x * half,
          c.$2 + math.cos(a) * r * k,
          c.$3 + math.sin(a) * r * flat * k,
        ), unit3((nx, math.cos(a) * (1 - nx.abs() * 0.6), math.sin(a) * (1 - nx.abs() * 0.6))));
      }
    }
    for (var i = 0; i < cuts.length - 1; i++) {
      for (var k = 0; k < around; k++) {
        final k1 = (k + 1) % around;
        m.quad(i * around + k, i * around + k1, (i + 1) * around + k1, (i + 1) * around + k);
      }
    }
    parts.add(m.part(material, side));
  }

  /// 테에 박은 큐빅: [시작, 끝, 개수, 크기] (알 둘레를 한 바퀴로 본 자리).
  void _studs(Json j, List<Offset> loop, double z, bool acetate, int side) {
    if (numsOf(j['studs'], const []) case [final from, final to, final count, final size, ...]) {
      final n = count.toInt().clamp(0, 24);
      final dir = _outward(loop);
      final off = numOf(j['thick'], 0) * 0.62;
      for (var i = 0; i < n; i++) {
        final u = n < 2 ? 0.0 : i / (n - 1);
        final at = ((from + (to - from) * u + 1) % 1 * loop.length).round() % loop.length;
        final p = loop[at] + dir[at] * off;
        final r = size * (1 - 0.45 * u);
        _ball(
          (p.dx, p.dy, _wrap(p.dx) + z),
          r,
          r,
          r * 0.62,
          side,
          GlassesMaterial.metal,
          color: colorOf(j['studCol']),
          facets: true,
        );
      }
    }
  }

  /// 귀로 넘어가는 다리.
  void _arm(Json j, double x, double y, int side) {
    final z = _wrap(x);
    final thin = kind == GlassesKind.full;
    final line = _smooth3([
      (x, y, z),
      (x - 0.03, y, z - 0.1),
      (math.min(x + 0.05, -1.22), y, z - 0.5),
      (-1.25, y - 0.02, z - 0.95),
      (-1.245, y - 0.05, z - 1.12),
    ], 20);
    _tube(
      line,
      thin ? 0.016 : 0.024,
      thin ? 0.02 : numOf(j['armH'], 0.055),
      side,
      thin ? GlassesMaterial.metal : GlassesMaterial.body,
      bend: false,
      arm: side,
    );
  }

  void _bridge(Json j, double inner, double h, double rim, double depth) {
    switch (kind) {
      case GlassesKind.browline:
        const y = 0.158;
        for (final (dy, r) in const [(0.0235, 0.0125), (0.0, 0.0135), (-0.0235, 0.0125)]) {
          _rod((0, y + dy, 0.022), 0.1, r, 0.8, 1, GlassesMaterial.metal);
        }
        for (final s in const [1, -1]) {
          _rod((-0.1, y, 0.018), 0.013, 0.038, 0.6, s, GlassesMaterial.metal);
          _rod((-0.128, y - 0.003, 0.004), 0.016, 0.033, 0.6, s, GlassesMaterial.body);
          _tube(
            [
              for (var i = 0; i < 16; i++)
                if (i / 16 * 2 * math.pi case final a)
                  (-0.2 + 0.021 * math.cos(a) * 0.92, -0.138 + 0.021 * math.sin(a), -0.014),
            ],
            0.0075,
            0.0075,
            s,
            GlassesMaterial.metal,
            closed: true,
          );
          _tube(
            _smooth3(const [(-0.167, -0.105, 0), (-0.18, -0.112, -0.02), (-0.2, -0.12, -0.02)], 6),
            0.008,
            0.008,
            s,
            GlassesMaterial.metal,
          );
        }
        _rod((0, y + 0.035, 0.012), 0.16, 0.0065, 1, 1, GlassesMaterial.metal);
      case GlassesKind.acetate:
        final y = numOf(j['bridgeY'], h * 0.12);
        final e = -inner - 0.03;
        final m = _Mesh();
        const n = 14;
        double bow(double a, double b, double u) =>
            a * (1 - u) * (1 - u) + 2 * b * u * (1 - u) + a * u * u;
        for (var i = 0; i <= n; i++) {
          final u = i / n;
          final x = -e + 2 * e * u;
          final (t, b) = (y + bow(0.05, 0.10, u), y + bow(-0.07, 0.02, u));
          final z = depth / 2 + 0.014;
          m
            ..add((x, t + 0.012, -depth / 2), (0, 1, 0))
            ..add((x, t + 0.009, z - 0.007), (0, 0.8, 0.6))
            ..add((x, t - 0.004, z), (0, 0.12, 0.99))
            ..add((x, b + 0.004, z), (0, -0.12, 0.99))
            ..add((x, b - 0.009, z - 0.007), (0, -0.8, 0.6))
            ..add((x, b - 0.012, -depth / 2), (0, -1, 0));
        }
        for (var i = 0; i < n; i++) {
          for (var k = 0; k < 5; k++) {
            m.quad(i * 6 + k, (i + 1) * 6 + k, (i + 1) * 6 + k + 1, i * 6 + k + 1);
          }
        }
        parts.add(m.part(GlassesMaterial.body, 1));
      case GlassesKind.full:
        final e = -inner;
        final y = numOf(j['bridgeY'], h * 0.12);
        void bar(List<V3> line, double r) =>
            _tube(_smooth3(line, 18), r, r, 1, GlassesMaterial.metal, bend: false);
        bar([
          (-e, y - 0.02, _wrap(e)),
          (-e * 0.5, y + 0.05, 0.02),
          (e * 0.5, y + 0.05, 0.02),
          (e, y - 0.02, _wrap(e)),
        ], rim * 1.1);
        if (j['double'] == true) {
          bar([
            (-e - 0.2, y + h * 0.325, _wrap(e) + 0.01),
            (0, y + h * 0.37, 0.01),
            (e + 0.2, y + h * 0.325, _wrap(e) + 0.01),
          ], rim);
        }
    }
  }

  /// 닫힌 선에서 바깥을 보는 쪽.
  static List<Offset> _outward(List<Offset> line) {
    final n = line.length;
    var area = 0.0;
    for (var i = 0; i < n; i++) {
      final (a, b) = (line[i], line[(i + 1) % n]);
      area += a.dx * b.dy - b.dx * a.dy;
    }
    final s = area > 0 ? 1.0 : -1.0;
    return [
      for (var i = 0; i < n; i++)
        if (line[(i + 1) % n] - line[(i - 1 + n) % n] case final t)
          Offset(t.dy, -t.dx) * (s / math.max(t.distance, 1e-9)),
    ];
  }

  /// 안을 삼각형으로 채운다 (귀 자르기).
  static List<(int, int, int)> _fill(List<Offset> line) {
    double cross(Offset a, Offset b, Offset c) =>
        (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);
    var ids = [for (var i = 0; i < line.length; i++) i];
    var area = 0.0;
    for (var i = 0; i < line.length; i++) {
      final (a, b) = (line[i], line[(i + 1) % line.length]);
      area += a.dx * b.dy - b.dx * a.dy;
    }
    if (area < 0) ids = ids.reversed.toList();
    final out = <(int, int, int)>[];
    var guard = line.length * line.length;
    while (ids.length > 3 && guard-- > 0) {
      var cut = false;
      for (var i = 0; i < ids.length; i++) {
        final (a, b, c) = (
          ids[(i - 1 + ids.length) % ids.length],
          ids[i],
          ids[(i + 1) % ids.length],
        );
        if (cross(line[a], line[b], line[c]) <= 1e-12) continue;
        final clear = ids.every(
          (k) =>
              k == a ||
              k == b ||
              k == c ||
              !(cross(line[a], line[b], line[k]) >= 0 &&
                  cross(line[b], line[c], line[k]) >= 0 &&
                  cross(line[c], line[a], line[k]) >= 0),
        );
        if (!clear) continue;
        out.add((a, b, c));
        ids.removeAt(i);
        cut = true;
        break;
      }
      if (!cut) ids.removeAt(0);
    }
    if (ids.length == 3) out.add((ids[0], ids[1], ids[2]));
    return out;
  }

  static List<V3> _smooth3(List<V3> p, int n) {
    final xy = _Curve([for (final q in p) Offset(q.$1, q.$2)]);
    final zy = _Curve([for (final q in p) Offset(q.$3, q.$2)]);
    return [
      for (var i = 0; i < n; i++)
        if (i / (n - 1) case final u) (xy.at(u).dx, xy.at(u).dy, zy.at(u).dx),
    ];
  }

  // 반테: 오너가 좋다고 한 모양 — 건드리지 않는다.
  static const _browTop = [
    Offset(-1.3111, 0.2657),
    Offset(-1.2972, 0.2821),
    Offset(-1.182, 0.2961),
    Offset(-1.0668, 0.3092), //
    Offset(-0.9516, 0.3188),
    Offset(-0.8364, 0.3271),
    Offset(-0.7212, 0.3304),
    Offset(-0.606, 0.3285),
    Offset(-0.4908, 0.3208),
    Offset(-0.3894, 0.3077),
    Offset(-0.3065, 0.2874),
    Offset(-0.2373, 0.2594),
    Offset(-0.182, 0.2242),
    Offset(-0.1452, 0.186),
    Offset(-0.1295, 0.1449),
    Offset(-0.1267, 0.1063),
    Offset(-0.1341, 0.0652),
    Offset(-0.1498, 0.029),
    Offset(-0.1682, 0.0068),
    Offset(-0.1811, 0.0097),
    Offset(-0.1972, 0.0411),
    Offset(-0.2189, 0.087),
    Offset(-0.2512, 0.1353),
    Offset(-0.3065, 0.1787),
    Offset(-0.3756, 0.2111),
    Offset(-0.4677, 0.2406),
    Offset(-0.5599, 0.256),
    Offset(-0.6521, 0.2643),
    Offset(-0.7442, 0.2647),
    Offset(-0.8364, 0.258),
    Offset(-0.9055, 0.2464),
    Offset(-0.9793, 0.2242),
    Offset(-1.03, 0.1966), Offset(-1.0668, 0.1594), Offset(-1.0899, 0.1111), Offset(-1.1037, 0.058),
    Offset(-1.1111, 0.0048),
    Offset(-1.1175, -0.0367),
    Offset(-1.1406, -0.0435),
    Offset(-1.182, -0.0338),
    Offset(-1.2005, -0.0145),
    Offset(-1.2143, 0.029),
    Offset(-1.2327, 0.0676),
    Offset(-1.2604, 0.0957),
    Offset(-1.2926, 0.1159), Offset(-1.3083, 0.1498), Offset(-1.3129, 0.2077),
  ];
  static const _browRimLow = [
    Offset(-1.1175, -0.0483),
    Offset(-1.1106, -0.1208),
    Offset(-1.0945, -0.1932),
    Offset(-1.0645, -0.2802), //
    Offset(-1.0138, -0.372),
    Offset(-0.9493, -0.4541),
    Offset(-0.8756, -0.5193),
    Offset(-0.7903, -0.57),
    Offset(-0.6982, -0.6014),
    Offset(-0.606, -0.6111),
    Offset(-0.523, -0.6063),
    Offset(-0.4401, -0.5845),
    Offset(-0.3571, -0.5435),
    Offset(-0.2834, -0.4855),
    Offset(-0.2281, -0.4203),
    Offset(-0.1935, -0.3527),
    Offset(-0.1728, -0.2802),
    Offset(-0.1636, -0.1932),
    Offset(-0.1645, -0.0966),
    Offset(-0.1728, -0.0048),
  ];
  static const List<Offset> _browRim = [
    ..._browRimLow, //
    Offset(-0.1811, 0.0242),
    Offset(-0.1972, 0.0531),
    Offset(-0.2189, 0.1014),
    Offset(-0.2512, 0.1498),
    Offset(-0.3065, 0.1932),
    Offset(-0.3756, 0.2271),
    Offset(-0.4677, 0.256),
    Offset(-0.5599, 0.2705),
    Offset(-0.6521, 0.2778),
    Offset(-0.7442, 0.2783),
    Offset(-0.8364, 0.2725),
    Offset(-0.9055, 0.2609),
    Offset(-0.9793, 0.2386),
    Offset(-1.0392, 0.2101),
    Offset(-1.0806, 0.1691),
    Offset(-1.1037, 0.1159),
    Offset(-1.1152, 0.058), Offset(-1.1189, 0),
  ];
}

/// full = 금속 테(무테 포함), browline = 반테, acetate = 뿔테.
enum GlassesKind { full, browline, acetate }

/// 점들을 지나는 매끈한 선 (centripetal Catmull-Rom — 모서리에서 고리가 안 생긴다).
class _Curve {
  new(this._p, {this.closed = false});

  final List<Offset> _p;
  final bool closed;

  Offset at(double u) {
    final n = _p.length;
    final s = u * (closed ? n : n - 1);
    var i = s.floor();
    var w = s - i;
    if (!closed && i >= n - 1) (i, w) = (n - 2, 1);
    Offset p(int k) {
      if (closed) return _p[(k % n + n) % n];
      if (k < 0) return _p[0] * 2 - _p[1];
      if (k >= n) return _p[n - 1] * 2 - _p[n - 2];
      return _p[k];
    }

    final (a, b, c, d) = (p(i - 1), p(i), p(i + 1), p(i + 2));
    double gap(Offset x, Offset y) => math.max(math.sqrt((y - x).distance), 1e-4);
    final (g0, g1, g2) = (gap(a, b), gap(b, c), gap(c, d));
    final m1 = ((b - a) / g0 - (c - a) / (g0 + g1) + (c - b) / g1) * g1;
    final m2 = ((c - b) / g1 - (d - b) / (g1 + g2) + (d - c) / g2) * g1;
    final (w2, w3) = (w * w, w * w * w);
    return b * (2 * w3 - 3 * w2 + 1) +
        m1 * (w3 - 2 * w2 + w) +
        c * (3 * w2 - 2 * w3) +
        m2 * (w3 - w2);
  }

  /// 길이로 고르게 [n] 점.
  List<Offset> even(int n) {
    const fine = 640;
    final all = [for (var i = 0; i <= fine; i++) at(i / fine)];
    final far = [0.0];
    for (var i = 1; i <= fine; i++) {
      far.add(far.last + (all[i] - all[i - 1]).distance);
    }
    final out = <Offset>[];
    var i = 0;
    for (var k = 0; k < n; k++) {
      final want = far.last * k / (closed ? n : n - 1);
      while (i < fine - 1 && far[i + 1] < want) {
        i++;
      }
      final span = math.max(far[i + 1] - far[i], 1e-9);
      out.add(Offset.lerp(all[i], all[i + 1], ((want - far[i]) / span).clamp(0, 1))!);
    }
    return out;
  }
}

class _Mesh {
  final _at = <V3>[];
  final _normal = <V3>[];
  final List<Color?> _color = [];
  final _index = <int>[];

  int get count => _at.length;

  void add(V3 at, V3 normal, [Color? color]) {
    _at.add(at);
    _normal.add(normal);
    _color.add(color);
  }

  void tri(int a, int b, int c) => _index.addAll([a, b, c]);
  void quad(int a, int b, int c, int d) => _index.addAll([a, b, c, a, c, d]);

  GlassesPart part(
    GlassesMaterial material,
    int side, {
    bool bend = false,
    bool colored = false,
    int arm = 0,
  }) {
    final at = Float32List(count * 3);
    final normal = Float32List(count * 3);
    for (var i = 0; i < count; i++) {
      final (x, y, z) = _at[i];
      var n = _normal[i];
      if (bend) n = unit3((n.$1 + 0.1 * x * n.$3, n.$2, n.$3));
      at[i * 3] = x * side;
      at[i * 3 + 1] = y;
      at[i * 3 + 2] = z + (bend ? GlassesModel._wrap(x) : 0);
      normal[i * 3] = n.$1 * side;
      normal[i * 3 + 1] = n.$2;
      normal[i * 3 + 2] = n.$3;
    }
    return GlassesPart(
      material,
      at,
      normal,
      Uint16List.fromList(_index),
      color: colored
          ? Int32List.fromList([for (final c in _color) (c ?? const Color(0xFFFFFFFF)).toARGB32()])
          : null,
      arm: arm,
    );
  }
}
