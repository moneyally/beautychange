import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_atlas.dart';
import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/mesh_data.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';

/// 거울 조각 뿌리기 (ADR 0062). 점을 찍는 게 아니라 각도가 제각각인 작은 거울 조각이다 — 대부분은 은은하고,
/// 빛을 맞은 몇 개만 터진다. 고개를 돌리면 다른 조각이 터진다.
///
/// 어디에 몇 개를 놓을지는 기준 얼굴에서 **한 번만** 정하고, 장면마다는 옮기고 빛만 다시 잰다.
class Sprinkle {
  new(Json j)
    : _place = jsonEncode([for (final k in _placing) j[k]]),
      _seed = numOf(j['seed'], 1).toInt(),
      _per = numOf(j['per'], 900).clamp(0, 16000),
      _size = numOf(j['size'], 0.022),
      _vary = numOf(j['vary'], 2),
      _spread = numOf(j['spread'], 0.55),
      _body = numOf(j['body'], 0.75),
      _glint = numOf(j['glint'], 1),
      _sharp = numOf(j['sharp'], 70),
      _iri = numOf(j['iri'], 0),
      _halo = numOf(j['halo'], 0.22),
      _cross = numOf(j['cross'], 0.05),
      _crossSize = numOf(j['crossSize'], 7),
      _shine = numOf(j['shine'], 0.6),
      _low = numOf(j['low'], 0.7),
      _rim = numOf(j['rim'], 0.42),
      _edge = numOf(j['edge'], 1),
      _clump = numOf(j['clump'], 0.35),
      _clumpSize = numOf(j['clumpSize'], 0.22),
      _upright = j['upright'] == true,
      _holes = j['holes'] != false,
      _skinOnly = j['skinOnly'] != false,
      _colors = switch (colorsOf(j['cols'])) {
        [] => const [Color(0xFFFFFFFF)],
        final l => l,
      },
      _glintColor = colorOf(j['glintCol']),
      _shapes = [
        for (final s in j['shape'] is List<Object?> ? j['shape']! as List<Object?> : [j['shape']])
          GrainShape.values.asNameMap()[s] ?? GrainShape.flake,
      ],
      _where = [for (final x in listOf(j['where'])) Spot(x)],
      _not = [for (final x in listOf(j['not'])) Spot(x)],
      _air = j['air'] == true,
      _plate = j['path'] is String ? _Plate(j) : null;

  /// 알갱이가 놓이는 자리를 정하는 값들. 색·크기·양·빛은 자리와 상관없다 → 이 값들이 같으면 뿌려 둔 것을 같이 쓴다
  /// (안 그러면 만들기 판에서 색을 바꿀 때마다 0.1초씩 멈춘다).
  static const _placing = [
    ...['seed', 'per', 'where', 'not', 'holes', 'rim', 'clump', 'clumpSize', 'vary', 'air'],
    ...['path', 'line', 'scale', 'sxx', 'rot', 'x', 'y', 'mirror'],
  ];
  final String _place;
  final int _seed;
  final double _per;
  final double _size;
  final double _vary;
  final double _spread;
  final double _body;
  final double _glint;
  final double _sharp;
  final double _iri;
  final double _halo;
  final double _cross;
  final double _crossSize;
  final double _shine;
  final double _low;
  final double _rim;
  final double _edge;
  final double _clump;
  final double _clumpSize;
  final bool _upright;
  final bool _holes;
  final bool _skinOnly;
  final List<Color> _colors;
  final Color _glintColor;
  final List<GrainShape> _shapes;
  final List<Spot> _where;
  final List<Spot> _not;

  /// 얼굴 살이 아니라 얼굴 둘레 공기에 뜬 것 (눈·비눗방울).
  final bool _air;

  /// 머리에 붙은 모양(귀·링) 안이나 테두리에 뿌리는 것.
  final _Plate? _plate;

  late final _Grains _grains = _Grains.shared(this);

  /// 놓인 알갱이 수 (시험·성능 확인용).
  int get count => _grains.n;

  /// 같은 자리에 뿌려 둔 것을 같이 쓰나 (시험용).
  bool sharesGrainsWith(Sprinkle o) => identical(_grains, o._grains);

  /// [t] = 반짝임 바퀴 수 (36 바퀴 뒤엔 처음과 똑같다). [amount] = 사용자가 정한 양 (1 = 만든 그대로, 넘으면 알갱이가 커지고
  /// 더 반짝인다), [most] = 이 폰에서 한 번에 그릴 수.
  void paint(
    Canvas canvas,
    MeshFace f,
    GrainAtlas atlas,
    double t, {
    double amount = 1,
    int most = 9000,
  }) {
    final g = _grains;
    // 얼굴이 작으면 알갱이가 1픽셀보다 작아진다 → 그만큼 덜 그리고 조금 크게 (자글자글한 잡티가 안 되게).
    final pixel = _size * f.e;
    final few = pixel < 1.4 ? math.pow(pixel / 1.4, 2).toDouble() : 1.0;
    final n = math.min(most, (g.n * amount.clamp(0, 1) * few).round());
    if (n <= 0) return;
    final more = math.max(0, amount - 1);
    final size = math.max(_size * (1 + more * 0.45), 1.4 / f.e);
    final body = _Batch.body..start(n);
    final light = _Batch.light..start(n * 3);
    final wave = t * 2 * math.pi;
    final h = f.head;
    final turn = f.roll;
    // 터지는 빛은 어두운 데서도 살아 있어야 글리터다 → 절반만 따라간다.
    final flash = 0.5 + 0.5 * f.lit;
    for (var i = 0; i < n; i++) {
      final double x;
      final double y;
      final double nx;
      final double ny;
      final double nz;
      var show = 1.0;
      final ph = g.phase[i];
      if (g.tri != null) {
        final q = g.tri![i];
        final a = meshTriangles[q];
        final b = meshTriangles[q + 1];
        final c = meshTriangles[q + 2];
        final u = g.u[i];
        final v = g.v[i];
        final w = 1 - u - v;
        final kx = f.nx[a] * w + f.nx[b] * u + f.nx[c] * v;
        final ky = f.ny[a] * w + f.ny[b] * u + f.ny[c] * v;
        final kz = f.nz[a] * w + f.nz[b] * u + f.nz[c] * v;
        final l = 1 / (math.sqrt(kx * kx + ky * ky + kz * kz) + 1e-9);
        (nx, ny, nz) = (kx * l, ky * l, kz * l);
        // 옆으로 돌아가는 가장자리에서 저절로 사라진다 → 가면 같은 테두리가 안 생긴다.
        show *= smoothstep(0.12, 0.12 + 0.45 * _edge, nz);
        if (show <= 0.01) continue;
        x = f.x[a] * w + f.x[b] * u + f.x[c] * v;
        y = f.y[a] * w + f.y[b] * u + f.y[c] * v;
      } else {
        final z = _plate?.z ?? 0;
        // 큰 것이 앞에 있는 것처럼 더 빨리 떨어지고, 바람에 살짝 흔들린다. 속도는 0.2 씩만 —
        // 그래야 [faceFxTurns] 바퀴 뒤에 모두 제자리로 와서 되풀이할 때 안 튄다.
        final fast = 0.6 + 0.2 * (g.scale[i] * 2).round().clamp(0, 4);
        final gy = _air ? (g.v[i] + t * fast + _drop) % (2 * _drop) - _drop : g.v[i];
        final gx = _air ? g.u[i] + 0.14 * math.sin(wave / 4 + ph) : g.u[i];
        final p = h.project(gx, gy, z);
        (x, y) = (p.dx, p.dy);
        (nx, ny, nz) = (h.r2.$1, h.r2.$2, h.r2.$3.abs());
        if (_air) {
          // 한 바퀴의 처음과 끝에서 옅어진다 (위에서 툭 나타나지 않게), 얼굴 앞은 비운다.
          show *= smoothstep(-_drop, -2.9, gy) * (1 - smoothstep(2.9, _drop, gy));
          show *= smoothstep(1.25, 1.75, math.sqrt(gx * gx + (gy - 0.4) * (gy - 0.4) * 0.6));
        }
      }
      if (x < 0 || y < 0 || x > f.size.width || y > f.size.height) continue;
      var lit = 0.6;
      if (f.patch case final patch? when g.tri != null) {
        final (l, s) = patch.at(x, y, f.size);
        lit = l;
        if (_skinOnly) show *= smoothstep(0.25, 0.75, s);
        if (show <= 0.01) continue;
      }
      // 조각이 보는 쪽 = 살이 보는 쪽 + 제각각 기운 만큼 + 살짝 흔들림.
      final tl = 1 / (math.sqrt(nz * nz + nx * nx) + 1e-9);
      final tx = nz * tl;
      final tz = -nx * tl;
      final bx = ny * tz;
      final by = nz * tx - nx * tz;
      final bz = -ny * tx;
      final ga = (g.gx[i] + 0.22 * math.sin(wave + ph)) * _spread;
      final gb = (g.gy[i] + 0.22 * math.cos(wave + ph * 2)) * _spread;
      var fx = nx + tx * ga + bx * gb;
      var fy = ny + by * gb;
      var fz = nz + tz * ga + bz * gb;
      final fl = 1 / (math.sqrt(fx * fx + fy * fy + fz * fz) + 1e-9);
      fx *= fl;
      fy *= fl;
      fz *= fl;
      final d1 = fx * _h1x + fy * _h1y + fz * _h1z;
      final d2 = fx * _h2x + fy * _h2y + fz * _h2z;
      final spark =
          (d1 <= 0 ? 0.0 : math.pow(d1, _sharp).toDouble()) +
          0.6 * (d2 <= 0 ? 0.0 : math.pow(d2, _sharp * 1.4).toDouble());
      final around = _shine + (1 - _shine) * lit;
      final bright =
          (_low + (1.12 - _low) * math.max(0, fx * _l1x + fy * _l1y + fz * _l1z)) *
          around *
          1.1 *
          f.lit;
      final rc = g.pick[i];
      var c = _colors[rc % _colors.length];
      if (_iri > 0) c = Color.lerp(c, _rainbow(ph / 6.28 + fx * 1.6 + fy), _iri)!;
      final s0 = size * f.e * g.scale[i];
      final tilt = 0.55 + 0.45 * fz.abs();
      final cell = _shapes[(rc ~/ 7) % _shapes.length].index;
      final rot = _upright ? turn + (g.rot[i] - 3.14) * 0.16 : g.rot[i];
      body.put(
        cell,
        x,
        y,
        s0 * tilt,
        rot,
        (_body * show).clamp(0.0, 1.0),
        c.r * bright,
        c.g * bright,
        c.b * bright,
      );
      final e = (spark * _glint * (1 + more) * show * flash * (0.55 + 0.45 * around)).clamp(
        0.0,
        1.0,
      );
      if (e <= 0.04) continue;
      final hot = Color.lerp(c, _glintColor, 0.35 + 0.65 * e)!;
      light.put(cell, x, y, s0 * tilt * (1 + 0.25 * e), rot, e, hot.r, hot.g, hot.b);
      if (_halo > 0 && e > 0.3) {
        light.put(
          GrainShape.halo.index,
          x,
          y,
          s0 * 4.2,
          0,
          (e - 0.3) / 0.7 * _halo,
          hot.r,
          hot.g,
          hot.b,
        );
      }
      if (e > 0.55 && g.star[i] < _cross) {
        light.put(
          GrainShape.cross.index,
          x,
          y,
          size * f.e / 92 * _crossSize * (0.55 + 0.75 * g.big[i]),
          turn + 0.12,
          0.5 + 0.5 * e,
          hot.r,
          hot.g,
          hot.b,
        );
      }
    }
    body.draw(canvas, atlas, BlendMode.srcOver);
    light.draw(canvas, atlas, BlendMode.plus);
  }

  /// 떨어지는 알갱이가 눈높이에서 위아래로 가는 거리 (머리 단위).
  static const _drop = 3.6;

  static Color _rainbow(double h) {
    double k(double n) {
      final x = (n + h * 6) % 6;
      return 1 - math.max(0, math.min(1, math.min(x, 4 - x))) * 0.62;
    }

    return Color.from(alpha: 1, red: k(5), green: k(3), blue: k(1));
  }

  // 빛 두 개(왼쪽 위 큰 빛, 오른쪽 작은 빛)와 그 사이의 되비치는 방향.
  static const (double, double, double) _l1 = (-0.36, -0.52, 0.78);
  static const _l1x = -0.36;
  static const _l1y = -0.52;
  static const _l1z = 0.78;
  static final V3 _h1 = unit3(add3(_l1, (0, 0, 1)));
  static final V3 _h2 = unit3(add3((0.52, -0.12, 0.84), (0, 0, 1)));
  static final double _h1x = _h1.$1;
  static final double _h1y = _h1.$2;
  static final double _h1z = _h1.$3;
  static final double _h2x = _h2.$1;
  static final double _h2y = _h2.$2;
  static final double _h2z = _h2.$3;
}

/// 머리에 붙은 모양 위의 자리.
class _Plate {
  new(Json j)
    : path = pathOf(j['path']! as String),
      line = numOf(j['line'], 0),
      x = numOf(j['x'], 0),
      y = numOf(j['y'], 0),
      z = numOf(j['z'], 0),
      rot = numOf(j['rot'], 0),
      scale = numOf(j['scale'], 1),
      stretch = numOf(j['sxx'], 1),
      mirror = j['mirror'] == true;

  final Path path;
  final double line;
  final double x;
  final double y;
  final double z;
  final double rot;
  final double scale;
  final double stretch;
  final bool mirror;
}

/// 자리가 정해진 알갱이들.
class _Grains {
  new _(this.n, this.tri)
    : u = Float32List(n),
      v = Float32List(n),
      gx = Float32List(n),
      gy = Float32List(n),
      phase = Float32List(n),
      scale = Float32List(n),
      big = Float32List(n),
      rot = Float32List(n),
      star = Float32List(n),
      pick = Int32List(n);

  /// 자리 값이 같은 것은 한 번만 뿌린다. 오래 안 쓴 것부터 버린다.
  factory shared(Sprinkle s) {
    final g = _all.remove(s._place) ?? _Grains.of(s);
    _all[s._place] = g;
    if (_all.length > 60) _all.remove(_all.keys.first);
    return g;
  }

  factory of(Sprinkle s) {
    final rnd = math.Random(s._seed);
    double bell(double a, double b) =>
        math.sqrt(-2 * math.log(a + 1e-9)) * math.cos(2 * math.pi * b);
    double gauss() => bell(rnd.nextDouble(), rnd.nextDouble());
    final kept = <(int, double, double, double, double, double, double, double, int, double)>[];
    final plate = s._plate;
    if (plate == null && !s._air) {
      final where = s._where.isEmpty
          ? [
              Spot(const {'all': true}),
            ]
          : s._where;
      final not = [if (s._holes) ..._holes, ...s._not];
      final rim = s._rim;
      final oval = Spot({
        'line': const [
          10,
          109,
          67,
          103,
          54,
          21,
          162,
          127,
          234,
          93,
          132,
          58,
          172,
          136,
          150,
          149,
          176,
          148,
          152, //
        ],
        'r': [rim, rim, rim * 0.8, rim * 0.55, rim * 0.5],
      });
      for (var q = 0; q < meshTriangles.length; q += 3) {
        final a = canonAt(meshTriangles[q]);
        final b = canonAt(meshTriangles[q + 1]);
        final c = canonAt(meshTriangles[q + 2]);
        final cr = cross3(add3(b, a, -1), add3(c, a, -1));
        final want = math.sqrt(dot3(cr, cr)) / 2 * s._per;
        final n = want.floor() + (rnd.nextDouble() < want - want.floor() ? 1 : 0);
        for (var k = 0; k < n; k++) {
          // 난수는 늘 같은 개수를 뽑는다 (자리를 바꿔도 나머지 알갱이가 안 튀게).
          var u = rnd.nextDouble();
          var v = rnd.nextDouble();
          if (u + v > 1) {
            u = 1 - u;
            v = 1 - v;
          }
          final keep = rnd.nextDouble();
          final g1 = rnd.nextDouble();
          final g2 = rnd.nextDouble();
          final g3 = rnd.nextDouble();
          final g4 = rnd.nextDouble();
          final ph = rnd.nextDouble() * 6.28;
          final rs = rnd.nextDouble();
          final rot = rnd.nextDouble() * 6.28;
          final rc = rnd.nextInt(1 << 20);
          final rx = rnd.nextDouble();
          final w = 1 - u - v;
          final p = (
            a.$1 * w + b.$1 * u + c.$1 * v,
            a.$2 * w + b.$2 * u + c.$2 * v,
            a.$3 * w + b.$3 * u + c.$3 * v,
          );
          var d = 0.0;
          for (final x in where) {
            d = math.max(d, x.at(p));
          }
          // 남을 수 없는 것은 비싼 계산(눈·입 비우기, 테두리) 전에 버린다. 뒤의 곱은 다 1 이하다.
          if (d <= 0 || keep > d * 1.6) continue;
          final cs = s._clumpSize;
          final spot =
              noise(p.$1 / cs, p.$2 / cs, s._seed) * 0.65 +
              noise(p.$1 / cs * 2.3, p.$2 / cs * 2.3, s._seed + 9) * 0.35;
          d *= 1 - s._clump + s._clump * smoothstep(0.3, 0.7, spot) * 1.6;
          if (keep > d) continue;
          if (rim > 0) d *= 1 - oval.at(p);
          if (keep > d) continue;
          for (final x in not) {
            d *= 1 - x.at(p).clamp(0.0, 1.0);
          }
          if (keep > d) continue;
          kept.add((q, u, v, bell(g1, g2), bell(g3, g4), ph, rs, rot, rc, rx));
        }
      }
      return _pack(s, kept, rnd, skin: true);
    }
    final lines = plate == null || plate.line <= 0 ? null : plate.path.computeMetrics().toList();
    final length = lines?.fold<double>(0, (a, m) => a + m.length) ?? 0;
    final box = plate?.path.getBounds() ?? const Rect.fromLTRB(-3.2, -3.6, 3.2, 3.6);
    final sz = plate?.scale ?? 1;
    for (final side in [1, if (plate?.mirror ?? false) -1]) {
      final n =
          (lines != null && plate != null
                  ? length * sz * s._per * plate.line * 2
                  : box.width * box.height * sz * sz * s._per)
              .round();
      for (var k = 0; k < n; k++) {
        final ux = rnd.nextDouble();
        final uy = rnd.nextDouble();
        final keep = rnd.nextDouble();
        final gx = gauss();
        final gy = gauss();
        final ph = rnd.nextDouble() * 6.28;
        final g1 = gauss();
        final g2 = gauss();
        final rs = rnd.nextDouble();
        final rot = rnd.nextDouble() * 6.28;
        final rc = rnd.nextInt(1 << 20);
        final rx = rnd.nextDouble();
        Offset o;
        if (lines != null && lines.isNotEmpty) {
          var at = ux * length;
          var m = lines.first;
          for (final x in lines) {
            m = x;
            if (at <= x.length) break;
            at -= x.length;
          }
          final p = m.getTangentForOffset(at.clamp(0, m.length));
          if (p == null) continue;
          o = p.position + Offset(g1, g2) * plate!.line * 0.5 / sz;
        } else {
          o = Offset(box.left + ux * box.width, box.top + uy * box.height);
          if (plate != null && !plate.path.contains(o)) continue;
        }
        final ox = o.dx * (plate?.stretch ?? 1);
        final pr = plate?.rot ?? 0;
        final hx = ((ox * math.cos(pr) - o.dy * math.sin(pr)) * sz + (plate?.x ?? 0)) * side;
        final hy = (ox * math.sin(pr) + o.dy * math.cos(pr)) * sz + (plate?.y ?? 0);
        final spot = noise(hx.abs() / s._clumpSize + 40, hy / s._clumpSize + 40, s._seed);
        if (keep > 1 - s._clump + s._clump * smoothstep(0.35, 0.65, spot) * 1.6) continue;
        kept.add((0, hx, hy, gx, gy, ph, rs, rot, rc, rx));
      }
    }
    return _pack(s, kept, rnd, skin: false);
  }

  static final _all = <String, _Grains>{};

  final int n;

  /// 살 위면 삼각형 자리와 그 안의 (u, v), 아니면 null 이고 (u, v) = 머리 기준 (x, y).
  final Int32List? tri;
  final Float32List u;
  final Float32List v;
  final Float32List gx;
  final Float32List gy;
  final Float32List phase;
  final Float32List scale;
  final Float32List big;
  final Float32List rot;
  final Float32List star;
  final Int32List pick;

  // 눈·입·콧구멍은 늘 비운다.
  static final List<Spot> _holes = [
    Spot({
      'poly': [33, 246, 161, 160, 159, 158, 157, 173, 133, 155, 154, 153, 145, 144, 163, 7],
      'grow': 0.035,
    }),
    Spot({
      'poly': [
        61,
        185,
        40,
        39,
        37,
        0,
        267,
        269,
        270,
        409,
        291,
        375,
        321,
        405,
        314,
        17,
        84,
        181,
        91,
        146, //
      ],
      'grow': 0.02,
    }),
    Spot({
      'line': [98, 2],
      'r': 0.06,
      'soft': 0.5,
    }),
  ];

  // 만드는 길이 둘(살·모양)이라 함수가 읽기 쉽다.
  // ignore: prefer_constructors_over_static_methods
  static _Grains _pack(
    Sprinkle s,
    List<(int, double, double, double, double, double, double, double, int, double)> kept,
    math.Random rnd, {
    required bool skin,
  }) {
    // 앞에서부터 잘라 그려도 고르게 줄도록 섞어 둔다.
    kept.shuffle(rnd);
    final g = _Grains._(kept.length, skin ? Int32List(kept.length) : null);
    for (final (i, k) in kept.indexed) {
      g.tri?[i] = k.$1;
      g.u[i] = k.$2;
      g.v[i] = k.$3;
      g.gx[i] = k.$4;
      g.gy[i] = k.$5;
      g.phase[i] = k.$6;
      g.big[i] = k.$7;
      g.scale[i] = (0.5 + 1.25 * math.pow(k.$7, s._vary)) / 92;
      g.rot[i] = k.$8;
      g.pick[i] = k.$9;
      g.star[i] = k.$10;
    }
    return g;
  }
}

/// 한 번에 그리는 묶음 (drawRawAtlas). 그릴 때 엔진이 값을 베껴 가므로(display_list DlCanvas.DrawAtlas) 칸은 계속 다시 쓴다 —
/// 새로 만들면 한 겹에 0.9MB 를 1초에 서른 번 버린다.
class _Batch {
  static final body = _Batch();
  static final light = _Batch();

  Float32List _at = Float32List(0);
  Float32List _cell = Float32List(0);
  Int32List _color = Int32List(0);
  int _n = 0;

  void start(int most) {
    _n = 0;
    if (_color.length >= most) return;
    _at = Float32List(most * 4);
    _cell = Float32List(most * 4);
    _color = Int32List(most);
  }

  void put(
    int cell,
    double x,
    double y,
    double scale,
    double rot,
    double a,
    double r,
    double g,
    double b,
  ) {
    const side = GrainAtlas.cell;
    final i = _n * 4;
    final c = math.cos(rot) * scale;
    final s = math.sin(rot) * scale;
    _at[i] = c;
    _at[i + 1] = s;
    _at[i + 2] = x - c * side / 2 + s * side / 2;
    _at[i + 3] = y - s * side / 2 - c * side / 2;
    _cell[i] = cell * side;
    _cell[i + 1] = 0;
    _cell[i + 2] = (cell + 1) * side;
    _cell[i + 3] = side;
    int k(double v) => v <= 0 ? 0 : (v >= 1 ? 255 : (v * 255 + 0.5).toInt());
    _color[_n++] = k(a) << 24 | k(r) << 16 | k(g) << 8 | k(b);
  }

  void draw(Canvas canvas, GrainAtlas atlas, BlendMode blend) {
    if (_n == 0) return;
    canvas.drawRawAtlas(
      atlas.image,
      Float32List.sublistView(_at, 0, _n * 4),
      Float32List.sublistView(_cell, 0, _n * 4),
      Int32List.sublistView(_color, 0, _n),
      BlendMode.modulate,
      null,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = blend,
    );
  }
}
