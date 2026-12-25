// 효과 공장의 시험대. 앱에 들어가는 코드가 아니다.
// ignore_for_file: type=lint, strict_raw_type, inference_failure_on_untyped_parameter, inference_failure_on_collection_literal, inference_failure_on_function_invocation, inference_failure_on_instance_creation
// 얼굴 위에 뿌리는 재료 두 가지: 거울 조각(scatter)과 붙이는 보석(gems).
// 점을 찍는 게 아니라, 각도가 제각각인 작은 거울 조각이다. 대부분은 은은하고 빛을 맞은 몇 개만 터진다.
import 'dart:math' as m;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui';

import 'engine.dart';

typedef V3 = (double, double, double);
V3 _add(V3 a, V3 b, [double k = 1]) => (a.$1 + b.$1 * k, a.$2 + b.$2 * k, a.$3 + b.$3 * k);
double _dot(V3 a, V3 b) => a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;
V3 _cross(V3 a, V3 b) =>
    (a.$2 * b.$3 - a.$3 * b.$2, a.$3 * b.$1 - a.$1 * b.$3, a.$1 * b.$2 - a.$2 * b.$1);
V3 _norm(V3 a) {
  final l = m.sqrt(_dot(a, a)) + 1e-9;
  return (a.$1 / l, a.$2 / l, a.$3 / l);
}

double _ss(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double _hash(int x, int y, int s) {
  final v = m.sin(x * 127.1 + y * 311.7 + s * 74.7) * 43758.5453;
  return v - v.floorToDouble();
}

/// 부드러운 얼룩 0..1 (손으로 바른 듯 몰리는 곳과 성긴 곳).
double _noise(double x, double y, int s) {
  final ix = x.floor(), iy = y.floor();
  final fx = x - ix, fy = y - iy;
  final u = fx * fx * (3 - 2 * fx), v = fy * fy * (3 - 2 * fy);
  final a = _hash(ix, iy, s), b = _hash(ix + 1, iy, s);
  final c = _hash(ix, iy + 1, s), d = _hash(ix + 1, iy + 1, s);
  return (a + (b - a) * u) * (1 - v) + (c + (d - c) * u) * v;
}

/// 얼굴 위의 자리 하나. 기준 얼굴 좌표(눈 사이 = 1)에서 잰다. 왼쪽 절반만 적으면 오른쪽도 같다.
class Field {
  Field(Map j, Face f)
    : side = j['side'] as String?,
      amt = ((j['a'] ?? 1) as num).toDouble(),
      line = [
        for (final i in (j['line'] ?? []) as List)
          (f.canon[i as int][0], f.canon[i][1], f.canon[i][2]),
      ],
      r = [for (final x in _nums(j['r'] ?? .1)) x],
      soft = ((j['soft'] ?? 1) as num).toDouble(),
      off = _nums(j['off'] ?? [0, 0]),
      poly = [
        for (final i in (j['poly'] ?? []) as List) Offset(f.canon[i as int][0], f.canon[i][1]),
      ],
      grow = ((j['grow'] ?? 0) as num).toDouble(),
      all = j['all'] == true;
  static List<double> _nums(Object? v) => [
    for (final x in v is List ? v : [v]) (x as num).toDouble(),
  ];
  final String? side;
  final double amt, soft;
  final List<V3> line;
  final List<double> r, off;
  final bool all;

  /// 점들로 둘러싼 안쪽 (눈·입술). grow = 그만큼 넓히고 가장자리는 부드럽게.
  final List<Offset> poly;
  final double grow;
  double _in(double x, double y) {
    var inside = false;
    var near = 1e9;
    for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final a = poly[i], b = poly[j];
      if ((a.dy > y) != (b.dy > y) && x < (b.dx - a.dx) * (y - a.dy) / (b.dy - a.dy) + a.dx)
        inside = !inside;
      final ab = b - a, q = Offset(x, y) - a;
      final k = ((q.dx * ab.dx + q.dy * ab.dy) / (ab.distanceSquared + 1e-9)).clamp(0.0, 1.0);
      near = m.min(near, (q - ab * k).distance);
    }
    return _ss(-.012, .012, (inside ? near : -near) + grow);
  }

  double at(V3 p) {
    if (side == 'L' && p.$1 > 0 || side == 'R' && p.$1 < 0) return 0;
    if (all) return amt;
    if (poly.isNotEmpty)
      return _in(poly.every((q) => q.dx <= .02) ? -p.$1.abs() : p.$1, p.$2) * amt;
    final q = (-p.$1.abs() - off[0], p.$2 - off[1], p.$3);
    var best = 0.0;
    for (var i = 0; i < m.max(1, line.length - 1); i++) {
      final a = line[i], b = line[m.min(i + 1, line.length - 1)];
      final ab = _add(b, a, -1), aq = _add(q, a, -1);
      final k = (_dot(aq, ab) / (_dot(ab, ab) + 1e-9)).clamp(0.0, 1.0);
      final d0 = _add(aq, ab, -k);
      final d = m.sqrt(_dot(d0, d0));
      final s = (i + k) / m.max(1, line.length - 1) * (r.length - 1);
      final j = s.floor().clamp(0, r.length - 1), j1 = m.min(j + 1, r.length - 1);
      final rad = r[j] + (r[j1] - r[j]) * (s - j);
      if (rad > 0) best = m.max(best, 1 - _ss(1 - soft, 1, d / rad));
    }
    return best * amt;
  }
}

final _cells = <String, int>{
  'dot': 0,
  'flake': 1,
  'hex': 2,
  'halo': 3,
  'cross': 4,
  'heart': 5,
  'star': 6,
  'chip': 7,
  'moon': 8,
  'petal': 9,
  'foil': 10,
  'bokeh': 11,
};
ui.Image? _atlas;
Future<ui.Image> _sprites() async {
  if (_atlas != null) return _atlas!;
  const s = 96.0;
  final rec = PictureRecorder();
  final c = Canvas(rec);
  Path poly(List<double> v) => Path()
    ..addPolygon([for (var i = 0; i < v.length; i += 2) Offset(v[i], v[i + 1]) * s * .46], true);
  void cell(int i, void Function() f) {
    c
      ..save()
      ..translate((i + .5) * s, s / 2);
    f();
    c.restore();
  }

  Paint g(List<double> a, List<double> st) => Paint()
    ..shader = ui.Gradient.radial(Offset.zero, s * .46, [
      for (final x in a) Color.fromRGBO(255, 255, 255, x),
    ], st);
  final w = Paint()..color = const Color(0xFFFFFFFF);
  cell(0, () => c.drawCircle(Offset.zero, s * .46, g([1, 1, 0], [0, .72, 1])));
  cell(1, () => c.drawPath(poly([-.9, -.2, -.3, -.8, .6, -.7, .95, .1, .3, .85, -.6, .6]), w));
  cell(2, () => c.drawPath(poly([-.95, 0, -.48, -.83, .48, -.83, .95, 0, .48, .83, -.48, .83]), w));
  cell(3, () => c.drawCircle(Offset.zero, s * .46, g([.9, .34, .1, 0], [0, .16, .45, 1])));
  cell(4, () {
    for (final (a, b) in const [(1.0, .032), (.032, 1.0)]) {
      c
        ..save()
        ..scale(a, b);
      c.drawCircle(Offset.zero, s * .48, g([1, .55, 0], [0, .35, 1]));
      c.restore();
    }
    c.drawCircle(Offset.zero, s * .07, g([.9, 0], [0, 1]));
  });
  final h = Path()
    ..moveTo(0, .85)
    ..cubicTo(-1.45, -.1, -.85, -1.15, 0, -.42)
    ..cubicTo(.85, -1.15, 1.45, -.1, 0, .85);
  cell(5, () {
    c.scale(s * .46);
    c.drawPath(h, w);
  });
  cell(6, () {
    final p = <Offset>[];
    for (var i = 0; i < 10; i++) {
      p.add(Offset.fromDirection(-m.pi / 2 + i * m.pi / 5, s * .46 * (i.isEven ? 1 : .46)));
    }
    c.drawPath(Path()..addPolygon(p, true), w);
  });
  cell(7, () => c.drawPath(poly([-.95, -.3, .9, -.45, .7, .3, -.7, .45]), w));
  cell(8, () {
    final p = Path.combine(
      PathOperation.difference,
      Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: s * .44)),
      Path()..addOval(Rect.fromCircle(center: const Offset(s * .2, -s * .06), radius: s * .38)),
    );
    c.drawPath(p, w);
  });
  cell(9, () {
    c.scale(s * .46);
    c.drawPath(
      Path()
        ..moveTo(0, .95)
        ..cubicTo(-1.1, .2, -.8, -.9, -.18, -.92)
        ..lineTo(0, -.72)
        ..lineTo(.18, -.92)
        ..cubicTo(.8, -.9, 1.1, .2, 0, .95),
      w,
    );
  });
  cell(10, () {
    c.drawPath(
      poly([
        -.95,
        -.1,
        -.6,
        -.5,
        -.42,
        -.36,
        -.1,
        -.86,
        .22,
        -.6,
        .5,
        -.72,
        .62,
        -.2,
        .96,
        .04,
        .55,
        .28,
        .6,
        .66,
        .12,
        .5,
        -.2,
        .9,
        -.4,
        .44,
        -.78,
        .5,
      ]),
      w,
    );
  });
  cell(11, () => c.drawCircle(Offset.zero, s * .46, g([.62, .7, .95, 0], [0, .72, .86, 1])));
  return _atlas = await rec.endRecording().toImage((s * _cells.length).round(), s.round());
}

/// 그 자리의 카메라 밝기 (그늘에 있는 알갱이는 어둡고, 빛 받는 자리는 밝다).
class Lum {
  Lum(this.w, this.h, this.px);
  final int w, h;
  final Uint8List px;
  static final _of = <ui.Image, Lum>{};
  static Future<Lum> of(ui.Image s, [int size = 96]) async {
    if (_of[s] != null) return _of[s]!;
    final w = size, h = (size * s.height / s.width).round();
    final rec = PictureRecorder();
    Canvas(rec).drawImageRect(
      s,
      Offset.zero & Size(s.width.toDouble(), s.height.toDouble()),
      Offset.zero & Size(w.toDouble(), h.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.medium
        ..imageFilter = ImageFilter.blur(sigmaX: 1.2, sigmaY: 1.2, tileMode: TileMode.clamp),
    );
    final b = await (await rec.endRecording().toImage(w, h)).toByteData();
    return _of[s] = Lum(w, h, b!.buffer.asUint8List());
  }

  double alpha(double x, double y) =>
      px[((y * h).floor().clamp(0, h - 1) * w + (x * w).floor().clamp(0, w - 1)) * 4 + 3] / 255;

  double at(double x, double y) {
    final i = ((y * h).floor().clamp(0, h - 1) * w + (x * w).floor().clamp(0, w - 1)) * 4;
    return (px[i] * .3 + px[i + 1] * .59 + px[i + 2] * .11) / 255;
  }
}

List<V3> _pointNormals(Face f) {
  final n = List<V3>.filled(f.pts.length, (0, 0, 0));
  V3 p(int i) => (f.pts[i][0], f.pts[i][1], f.pts[i][2]);
  for (var t = 0; t < f.mesh.length; t += 3) {
    final a = f.mesh[t], b = f.mesh[t + 1], c = f.mesh[t + 2];
    final q = _cross(_add(p(b), p(a), -1), _add(p(c), p(a), -1));
    for (final i in [a, b, c]) {
      n[i] = _add(n[i], q);
    }
  }
  // 앞 = z 양수로 맞춘다 (코끝 점 기준).
  final s = n[4].$3 < 0 ? -1.0 : 1.0;
  return [for (final q in n) _norm((q.$1 * s, q.$2 * s, q.$3 * s))];
}

const V3 _l1 = (-.36, -.52, .78), _l2 = (.52, -.12, .84);
// 눈·입·콧구멍은 늘 비운다.
const _eye = [33, 246, 161, 160, 159, 158, 157, 173, 133, 155, 154, 153, 145, 144, 163, 7];
const _lips = [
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
  146,
];
const _holes = [
  {'poly': _eye, 'grow': .035},
  {'poly': _lips, 'grow': .02},
  {
    'line': [98, 2],
    'r': .06,
    'soft': .5,
  },
];
Color _hue(double h) => HSVish(h);
Color HSVish(double h) {
  double k(double n) {
    final x = (n + h * 6) % 6;
    return 1 - m.max(0, m.min(1, m.min(x, 4 - x))) * .62;
  }

  return Color.from(alpha: 1, red: k(5), green: k(3), blue: k(1));
}

Future<void> scatter(Canvas c, Map g, Face f, double t) async {
  final atlas = await _sprites();
  final lum = await Lum.of(f.src);
  final vn = _pointNormals(f);
  final flesh = await Lum.of(f.masks['face']!, 256);
  double num_(String k, double or) => ((g[k] ?? or) as num).toDouble();
  final seed = num_('seed', 1).toInt();
  final rnd = m.Random(seed);
  final where = [
    for (final x
        in (g['where'] ??
                [
                  {'all': true},
                ])
            as List)
      Field(x as Map, f),
  ];
  final not = [
    for (final x in [if (g['holes'] != false) ..._holes, ...(g['not'] ?? []) as List])
      Field(x as Map, f),
  ];
  final cols = [
    for (final x in (g['cols'] ?? ['FFFFFF']) as List) col('#$x'),
  ];
  final per = num_('per', 900), clump = num_('clump', .35), cs = num_('clumpSize', .22);
  final size = num_('size', .022), vary = num_('vary', 2), spread = num_('spread', .55);
  final body = num_('body', .75), glint = num_('glint', 1), sharp = num_('sharp', 70);
  final iri = num_('iri', 0), halo = num_('halo', .22), cross = num_('cross', .05);
  final shine = num_('shine', .6); // 그늘에서도 남는 밝기
  final shapes = [
    for (final x in (g['shape'] is List ? g['shape'] : [g['shape'] ?? 'flake']) as List) _cells[x]!,
  ];
  final up = g['upright'] == true;
  final edge = num_('edge', 1);
  final low = num_('low', .7); // 가장 어두운 조각의 밝기 (낮으면 때처럼 보인다)
  final rim = num_('rim', .42);
  final skinOnly = g['skinOnly'] != false;
  final oval = Field({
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
      152,
    ],
    'r': [rim, rim, rim * .8, rim * .55, rim * .5],
  }, f);
  final glintCol = col('#${g['glintCol'] ?? 'FFFFFF'}');

  final body0 = <RSTransform>[], bodyR = <Rect>[], bodyC = <Color>[];
  final add0 = <RSTransform>[], addR = <Rect>[], addC = <Color>[];
  Rect cell(int i) => Rect.fromLTWH(i * 96.0, 0, 96, 96);
  double gauss() =>
      m.sqrt(-2 * m.log(rnd.nextDouble() + 1e-9)) * m.cos(2 * m.pi * rnd.nextDouble());
  // 알갱이 하나를 그린다. 어디서 왔는지(얼굴 살·모양 안·머리카락)는 모른다.
  void put(
    double x,
    double y,
    V3 N,
    double face,
    double gx,
    double gy,
    double ph,
    double rs,
    double rot,
    int rc,
    double rx,
    double lm,
  ) {
    final T = _norm(_cross((0, 1, 0), N)), Bt = _cross(N, T);
    final sway = .22 * m.sin(t * 1.7 + ph), sway2 = .22 * m.cos(t * 1.3 + ph * 2);
    final fn = _norm(_add(_add(N, T, (gx + sway) * spread), Bt, (gy + sway2) * spread));
    final h1 = _norm(_add(_l1, (0, 0, 1))), h2 = _norm(_add(_l2, (0, 0, 1)));
    final sp =
        m.pow(m.max(0, _dot(fn, h1)), sharp) + .6 * m.pow(m.max(0, _dot(fn, h2)), sharp * 1.4);
    final amb = shine + (1 - shine) * lm;
    final br = (low + (1.12 - low) * m.max(0, _dot(fn, _l1))) * amb * 1.1;
    var k0 = cols[rc % cols.length];
    if (iri > 0) k0 = Color.lerp(k0, _hue(ph / 6.28 + fn.$1 * 1.6 + fn.$2), iri)!;
    final s0 = size * f.e * (.5 + 1.25 * m.pow(rs, vary)) / 92;
    final tilt = .55 + .45 * fn.$3.abs();
    final sprite = shapes[(rc ~/ 7) % shapes.length];
    final ro = up ? f.roll + (rot - 3.14) * .16 : rot;
    RSTransform at(double s, [double r = 0]) => RSTransform.fromComponents(
      rotation: r,
      scale: s,
      anchorX: 48,
      anchorY: 48,
      translateX: x,
      translateY: y,
    );
    body0.add(at(s0 * tilt, ro));
    bodyR.add(cell(sprite));
    bodyC.add(
      Color.from(
        alpha: (body * face).clamp(0.0, 1.0),
        red: (k0.r * br).clamp(0.0, 1.0),
        green: (k0.g * br).clamp(0.0, 1.0),
        blue: (k0.b * br).clamp(0.0, 1.0),
      ),
    );
    final e = (sp * glint * face * (.55 + .45 * amb)).clamp(0.0, 1.0);
    if (e > .04) {
      final gc = Color.lerp(k0, glintCol, .35 + .65 * e)!;
      add0.add(at(s0 * tilt * (1 + .25 * e), ro));
      addR.add(cell(sprite));
      addC.add(gc.withValues(alpha: e));
      if (halo > 0 && e > .3) {
        add0.add(at(s0 * 4.2));
        addR.add(cell(3));
        addC.add(gc.withValues(alpha: (e - .3) / .7 * halo));
      }
      if (e > .55 && rx < cross) {
        add0.add(at(size * f.e / 92 * num_('crossSize', 7) * (.55 + .75 * rs), f.roll + .12));
        addR.add(cell(4));
        addC.add(gc.withValues(alpha: .5 + .5 * e));
      }
    }
  }

  final plane = g['path'] != null || g['hair'] == true || g['air'] == true;
  for (var q = 0; !plane && q < f.mesh.length; q += 3) {
    final ia = f.mesh[q], ib = f.mesh[q + 1], ic = f.mesh[q + 2];
    V3 cp(int i) => (f.canon[i][0], f.canon[i][1], f.canon[i][2]);
    final A = cp(ia), B = cp(ib), C = cp(ic);
    final cr = _cross(_add(B, A, -1), _add(C, A, -1));
    final want = m.sqrt(_dot(cr, cr)) / 2 * per;
    final n = want.floor() + (rnd.nextDouble() < want - want.floor() ? 1 : 0);
    for (var k = 0; k < n; k++) {
      // 난수는 늘 같은 개수를 뽑는다 (자리를 바꿔도 나머지 알갱이가 안 튀게)
      var u = rnd.nextDouble(), v = rnd.nextDouble();
      if (u + v > 1) {
        u = 1 - u;
        v = 1 - v;
      }
      final keep = rnd.nextDouble(), gx = gauss(), gy = gauss(), ph = rnd.nextDouble() * 6.28;
      final rs = rnd.nextDouble(),
          rot = rnd.nextDouble() * 6.28,
          rc = rnd.nextInt(1 << 20),
          rx = rnd.nextDouble();
      final w0 = 1 - u - v;
      final cpnt = (
        A.$1 * w0 + B.$1 * u + C.$1 * v,
        A.$2 * w0 + B.$2 * u + C.$2 * v,
        A.$3 * w0 + B.$3 * u + C.$3 * v,
      );
      var d = 0.0;
      for (final x in where) {
        d = m.max(d, x.at(cpnt));
      }
      if (d <= 0) continue;
      for (final x in not) {
        d *= 1 - x.at(cpnt).clamp(0.0, 1.0);
      }
      final nz =
          _noise(cpnt.$1 / cs, cpnt.$2 / cs, seed) * .65 +
          _noise(cpnt.$1 / cs * 2.3, cpnt.$2 / cs * 2.3, seed + 9) * .35;
      d *= 1 - clump + clump * _ss(.3, .7, nz) * 1.6;
      if (rim > 0) d *= 1 - oval.at(cpnt);
      if (keep > d) continue;
      final N = _norm((
        vn[ia].$1 * w0 + vn[ib].$1 * u + vn[ic].$1 * v,
        vn[ia].$2 * w0 + vn[ib].$2 * u + vn[ic].$2 * v,
        vn[ia].$3 * w0 + vn[ib].$3 * u + vn[ic].$3 * v,
      ));
      // 얼굴이 옆으로 돌아가는 가장자리에서 저절로 사라진다 → 가면 같은 테두리가 안 생긴다
      final x = f.pts[ia][0] * w0 + f.pts[ib][0] * u + f.pts[ic][0] * v;
      final y = f.pts[ia][1] * w0 + f.pts[ib][1] * u + f.pts[ic][1] * v;
      var face = _ss(.12, .12 + .45 * edge, N.$3);
      // 머리카락·손·마스크 밑에 있는 알갱이는 안 보인다
      if (skinOnly) face *= _ss(.25, .75, flesh.alpha(x / f.size.width, y / f.size.height));
      if (face <= 0.01) continue;
      final lm = lum.at(x / f.size.width, y / f.size.height);
      put(x, y, N, face, gx, gy, ph, rs, rot, rc, rx, lm);
    }
  }
  if (plane) {
    // 머리 자세에 붙은 판 위에 뿌린다: 모양 안(path)·모양 테두리(line)·머리카락(hair)·얼굴 둘레 공기(air)
    final h = f.headFit;
    final N = _norm((h[0][2], h[1][2], m.sqrt(m.max(.01, h[0][0] * h[0][0] + h[1][0] * h[1][0]))));
    final hair = g['hair'] == true ? await Lum.of(f.masks['hair']!, 256) : null;
    final hide = g['behind'] == null ? null : await Lum.of(f.masks[g['behind']]!, 256);
    final person = g['air'] == true && g['front'] != true
        ? await Lum.of(f.masks['person']!, 256)
        : null;
    final path = g['path'] == null ? null : svg(g['path'] as String);
    final sz = num_('scale', 1),
        px = num_('x', 0),
        py = num_('y', 0),
        pz = num_('z', 0),
        pr = num_('rot', 0);
    final lineW = num_('line', 0);
    final metrics = path == null || lineW <= 0 ? null : path.computeMetrics().toList();
    final len = metrics?.fold(0.0, (a, x) => a + x.length) ?? 0;
    final box = path?.getBounds() ?? const Rect.fromLTRB(-3.2, -3.6, 3.2, 3.6);
    for (final sd in g['mirror'] == true ? [1.0, -1.0] : [1.0]) {
      final n =
          (metrics != null ? len * sz * per * lineW * 2 : box.width * box.height * sz * sz * per)
              .round();
      for (var k = 0; k < n; k++) {
        var ux = rnd.nextDouble(), uy = rnd.nextDouble();
        final keep = rnd.nextDouble(),
            gx = gauss(),
            gy = gauss(),
            ph = rnd.nextDouble() * 6.28,
            g1 = gauss(),
            g2 = gauss();
        final rs = rnd.nextDouble(),
            rot = rnd.nextDouble() * 6.28,
            rc = rnd.nextInt(1 << 20),
            rx = rnd.nextDouble();
        Offset o;
        if (metrics != null) {
          var at = ux * len;
          var mm = metrics.first;
          for (final x in metrics) {
            mm = x;
            if (at <= x.length) break;
            at -= x.length;
          }
          o =
              mm.getTangentForOffset(at.clamp(0, mm.length))!.position +
              Offset(g1, g2) * lineW * .5 / sz;
        } else {
          if (person != null) uy = (uy + t * .05 * (.6 + rs)) % 1; // 공기 알갱이는 천천히 내려온다
          o = Offset(box.left + ux * box.width, box.top + uy * box.height);
          if (path != null && !path.contains(o)) continue;
        }
        final ox = o.dx * num_('sxx', 1);
        final hx = (ox * m.cos(pr) - o.dy * m.sin(pr)) * sz + px,
            hy = (ox * m.sin(pr) + o.dy * m.cos(pr)) * sz + py;
        double q(List<double> r) => r[0] * hx * sd + r[1] * hy + r[2] * pz + r[3];
        final x = q(h[0]), y = q(h[1]);
        if (x < 0 || y < 0 || x > f.size.width || y > f.size.height) continue;
        final nx = x / f.size.width, ny = y / f.size.height;
        var a = 1.0;
        if (hair != null) a *= _ss(.55, .95, hair.alpha(nx, ny));
        if (hide != null) a *= 1 - _ss(.3, .7, hide.alpha(nx, ny));
        if (person != null) a *= 1 - _ss(.3, .7, person.alpha(nx, ny));
        final nz = _noise(hx / cs + 40, hy / cs + 40, seed);
        var d = 1 - clump + clump * _ss(.35, .65, nz) * 1.6;
        if (hair != null) d *= _ss(num_('to', .3), num_('from', -1.6), hy); // 정수리 쪽이 많고 끝으로 갈수록 성기다
        if (a <= .01 || keep > d) continue;
        put(x, y, N, a, gx, gy, ph, rs, rot, rc, rx, lum.at(nx, ny));
      }
    }
  }
  final fq = Paint()..filterQuality = FilterQuality.medium;
  if (body0.isNotEmpty) c.drawAtlas(atlas, body0, bodyR, bodyC, BlendMode.modulate, null, fq);
  if (add0.isNotEmpty) {
    c.drawAtlas(
      atlas,
      add0,
      addR,
      addC,
      BlendMode.modulate,
      null,
      Paint()
        ..filterQuality = FilterQuality.medium
        ..blendMode = BlendMode.plus,
    );
  }
}

/// 붙이는 보석: 점들을 잇는 선 위에 고르게 놓는다. 깎은 면마다 밝기가 다르다.
void gems(Canvas c, Map g, Face f, double t) {
  final vn = _pointNormals(f);
  final ids = [for (final x in g['line'] as List) x as int];
  final n = (g['n'] ?? 1) as int;
  final sz = Field._nums(g['size'] ?? .08), off = Field._nums(g['off'] ?? [0, 0]);
  final cols = [
    for (final x in (g['cols'] ?? ['FFFFFF']) as List) col('#$x'),
  ];
  final kinds = g['kind'] is List ? g['kind'] as List : [g['kind'] ?? 'gem'];
  final sides = switch (g['side']) {
    'L' => [1],
    'R' => [-1],
    'C' => [1],
    _ => [1, -1],
  };
  for (final sd in sides) {
    // 오른쪽은 기준 얼굴에서 좌우 짝이 되는 점을 찾는다
    int mate(int i) {
      if (sd == 1) return i;
      var b = i;
      var bd = 1e9;
      for (var k = 0; k < f.canon.length; k++) {
        final d =
            m.pow(f.canon[k][0] + f.canon[i][0], 2) +
            m.pow(f.canon[k][1] - f.canon[i][1], 2) +
            m.pow(f.canon[k][2] - f.canon[i][2], 2);
        if (d < bd) {
          bd = d.toDouble();
          b = k;
        }
      }
      return b;
    }

    final p = [for (final i in ids) mate(i)];
    final pos = [for (final i in p) f.off(f.p(i), off[0] * sd, off[1])];
    // 매끈한 선으로 잇는다
    final sm = <(Offset, V3)>[];
    if (pos.length == 1) {
      sm.add((pos[0], vn[p[0]]));
    } else {
      for (var i = 0; i < pos.length - 1; i++) {
        final a = pos[m.max(0, i - 1)],
            b = pos[i],
            cc = pos[i + 1],
            d = pos[m.min(pos.length - 1, i + 2)];
        for (var q = 0; q < 12; q++) {
          final u = q / 12;
          final x =
              (b * 2 +
                  (cc - a) * u +
                  (a * 2 - b * 5 + cc * 4 - d) * u * u +
                  (b * 3 - a - cc * 3 + d) * u * u * u) *
              .5;
          final na = vn[p[i]], nb = vn[p[i + 1]];
          sm.add((x, _norm(_add((na.$1 * (1 - u), na.$2 * (1 - u), na.$3 * (1 - u)), nb, u))));
        }
      }
      sm.add((pos.last, vn[p.last]));
    }
    final acc = [0.0];
    for (var i = 1; i < sm.length; i++) {
      acc.add(acc.last + (sm[i].$1 - sm[i - 1].$1).distance);
    }
    for (var k = 0; k < n; k++) {
      final w = n == 1 ? 0.0 : k / (n - 1);
      final want = acc.last * w;
      var i = acc.indexWhere((x) => x >= want - 1e-6);
      if (i < 0) i = acc.length - 1;
      final (o, N) = sm[i];
      final face = _ss(.1, .4, N.$3);
      if (face <= 0) continue;
      final q = w * (sz.length - 1);
      final j = q.floor().clamp(0, sz.length - 1), j1 = m.min(j + 1, sz.length - 1);
      final r = (sz[j] + (sz[j1] - sz[j]) * (q - j)) * f.e / 2;
      c.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, face));
      c
        ..translate(o.dx, o.dy)
        ..rotate(m.atan2(N.$2, N.$1))
        ..scale(.35 + .65 * N.$3, 1)
        ..rotate(-m.atan2(N.$2, N.$1) + f.roll)
        ..scale(r);
      _gem(
        c,
        '${kinds[k % kinds.length]}',
        cols[k % cols.length],
        N,
        t,
        k + sd * 3,
        ((g['rot'] ?? 0) as num).toDouble() * sd,
      );
      c.restore();
    }
  }
}

void _gem(Canvas c, String kind, Color k, V3 N, double t, int seed, double rot) {
  Path shape(double r) {
    if (kind == 'heart') {
      return Path()
        ..moveTo(0, .95 * r)
        ..cubicTo(-1.6 * r, -.1 * r, -.9 * r, -1.25 * r, 0, -.45 * r)
        ..cubicTo(.9 * r, -1.25 * r, 1.6 * r, -.1 * r, 0, .95 * r);
    }
    if (kind == 'drop') {
      return Path()
        ..moveTo(0, -1.45 * r)
        ..cubicTo(.35 * r, -.7 * r, .85 * r, -.25 * r, .85 * r, .3 * r)
        ..cubicTo(.85 * r, 1.25 * r, -.85 * r, 1.25 * r, -.85 * r, .3 * r)
        ..cubicTo(-.85 * r, -.25 * r, -.35 * r, -.7 * r, 0, -1.45 * r);
    }
    if (kind == 'marquise') {
      return Path()
        ..moveTo(0, -1.35 * r)
        ..quadraticBezierTo(.95 * r, 0, 0, 1.35 * r)
        ..quadraticBezierTo(-.95 * r, 0, 0, -1.35 * r);
    }
    return Path()..addOval(Rect.fromCircle(center: Offset.zero, radius: r));
  }

  c.rotate(rot);
  // 피부에 닿은 그림자
  c.drawPath(
    shape(1.04).shift(const Offset(.06, .2)),
    Paint()
      ..color = const Color(0x66301410)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .16),
  );
  if (kind == 'pearl') {
    c.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(-.28, -.34),
          1.5,
          [
            const Color(0xFFFFFFFF),
            Color.lerp(k, const Color(0xFFFFFFFF), .55)!,
            k,
            Color.lerp(k, const Color(0xFF7A6468), .55)!,
          ],
          [0, .3, .62, 1],
        ),
    );
    c.drawCircle(
      const Offset(.2, .42),
      .5,
      Paint()
        ..color = const Color(0x55FFF3EC)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .2),
    );
    c.drawOval(
      Rect.fromCenter(center: const Offset(-.34, -.42), width: .42, height: .3),
      Paint()
        ..color = const Color(0xF2FFFFFF)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .06),
    );
    return;
  }
  c
    ..save()
    ..clipPath(shape(1));
  final white = const Color(0xFFFFFFFF);
  Color lit(double v) => v < 1
      ? Color.lerp(Color.lerp(k, const Color(0xFF241A2C), .72)!, k, v.clamp(0, 1))!
      : Color.lerp(k, white, (v - 1).clamp(0, 1))!;
  c.drawPaint(Paint()..color = lit(.7));
  void tri(Offset a, Offset b, Offset d, double v) =>
      c.drawPath(Path()..addPolygon([a, b, d], true), Paint()..color = lit(v));
  Offset pt(double a, double r) => Offset(m.cos(a) * r, m.sin(a) * r);
  final la = m.atan2(-.8, -.6) + N.$1 * 1.4 + t * .12;
  const st = m.pi / 8;
  double hsh(int i) => _hash(i, seed, 5);
  // 바깥 깎은 면
  for (var i = 0; i < 8; i++) {
    final a = i * 2 * st;
    for (final (x, y, z, q) in [
      (pt(a - st, 1.7), pt(a + st, 1.7), pt(a, .58), 0.0),
      (pt(a, .58), pt(a + st, 1.7), pt(a + 2 * st, .58), st),
    ]) {
      final d = m.cos(a + q - la);
      tri(
        x,
        y,
        z,
        .55 +
            .75 * m.max(0, d) +
            .55 * m.pow(m.max(0, d), 6) +
            (hsh(i * 3 + (q > 0 ? 1 : 0)) - .5) * .7,
      );
    }
  }
  // 가운데 면: 안쪽에서 되비치는 별 무늬
  final tb = Path()..addPolygon([for (var i = 0; i < 8; i++) pt(i * 2 * st, .6)], true);
  c
    ..save()
    ..clipPath(tb);
  for (var i = 0; i < 16; i++) {
    final a = i * st;
    tri(
      Offset.zero,
      pt(a, .7),
      pt(a + st, .7),
      kind == 'gem'
          ? (i.isEven ? 1.05 + .9 * hsh(i + 40) : .25 + .75 * hsh(i + 60))
          : .55 + .95 * hsh(i + 40),
    );
  }
  c.drawPaint(
    Paint()
      ..shader = ui.Gradient.linear(const Offset(-.6, -.6), const Offset(.5, .5), [
        const Color(0x99FFFFFF),
        const Color(0x00FFFFFF),
      ]),
  );
  c.restore();
  c.drawPath(
    tb,
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .035
      ..color = const Color(0x77FFFFFF),
  );
  c.restore();
  c.drawPath(
    shape(.97),
    Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .07
      ..shader = ui.Gradient.linear(
        const Offset(-.7, -.8),
        const Offset(.7, .8),
        [
          const Color(0xDDFFFFFF),
          const Color(0x22FFFFFF),
          Color.lerp(k, const Color(0xFF3A2A44), .6)!.withValues(alpha: .7),
        ],
        [0, .5, 1],
      ),
  );
  if (hsh(90) > .35) {
    c.save();
    c.translate(-.38, -.42);
    for (final (a, b) in const [(1.5, .07), (.07, 1.5)]) {
      c
        ..save()
        ..scale(a, b);
      c.drawCircle(
        Offset.zero,
        1,
        Paint()..shader = ui.Gradient.radial(Offset.zero, 1, [white, const Color(0x00FFFFFF)]),
      );
      c.restore();
    }
    c.restore();
  }
}
