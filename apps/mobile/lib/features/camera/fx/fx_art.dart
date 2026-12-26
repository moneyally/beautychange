import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/fx_values.dart';
import 'package:beautychange/features/camera/fx/mesh_data.dart';
import 'package:beautychange/features/camera/fx/mesh_face.dart';

/// 살에 스미는 색 (볼터치·섀도). 얼굴 면을 따라 퍼지고 가장자리는 저절로 옅어진다 (ADR 0062).
class SkinTint {
  new(Json j)
    : _x = numOf(j['x'], 0.5),
      _y = numOf(j['y'], 0.5),
      _size = math.max(numOf(j['size'], 0.3), 1e-3),
      _flat = math.max(numOf(j['sy'], 1), 1e-3),
      _alpha = numOf(j['alpha'], 0.5).clamp(0, 1),
      _color = colorOf(j['col']),
      _both = j['mirror'] != false;

  final double _x;
  final double _y;
  final double _size;
  final double _flat;
  final double _alpha;
  final Color _color;
  final bool _both;

  /// 점마다 얼마나 진한지 (기준 얼굴에서 한 번만).
  late final Float32List _weight = () {
    final w = Float32List(MeshFace.count);
    for (var i = 0; i < w.length; i++) {
      for (final cx in [_x, if (_both) 1 - _x]) {
        final dx = (meshUv[i * 2] - cx) / (_size / 2);
        final dy = (meshUv[i * 2 + 1] - _y) / (_size / 2 * _flat);
        final d = math.sqrt(dx * dx + dy * dy);
        final a = d >= 1
            ? 0.0
            : d < 1 / 3
            ? 1 - d * 3 * 0.37
            : d < 2 / 3
            ? 0.63 - (d * 3 - 1) * 0.44
            : 0.19 * (3 - d * 3);
        w[i] = math.max(w[i], a);
      }
    }
    return w;
  }();

  void paint(Canvas canvas, MeshFace f, {double amount = 1}) {
    final at = Float32List(MeshFace.count * 2);
    final colors = Int32List(MeshFace.count);
    for (var i = 0; i < MeshFace.count; i++) {
      at[i * 2] = f.x[i];
      at[i * 2 + 1] = f.y[i];
      final (_, skin) = f.patch?.at(f.x[i], f.y[i], f.size) ?? (0.6, 1.0);
      final a = _weight[i] * _alpha * amount * smoothstep(0, 0.35, f.nz[i]) * skin;
      colors[i] = Color.lerp(const Color(0xFFFFFFFF), _color, a.clamp(0, 1))!.toARGB32();
    }
    final v = Vertices.raw(VertexMode.triangles, at, colors: colors, indices: _index);
    canvas.drawVertices(v, BlendMode.dst, Paint()..blendMode = BlendMode.multiply);
    v.dispose();
  }

  static final Uint16List _index = Uint16List.fromList(meshTriangles);
}

/// 머리나 살에 붙는 그림 한 장 (귀·링·나비 날개·코).
class FaceArt {
  new(Json j)
    : _path = pathOf(j['path'] as String? ?? ''),
      _onSkin = j['on'] == 'skin',
      _x = numOf(j['x'], 0),
      _y = numOf(j['y'], 0),
      _z = numOf(j['z'], 0),
      _rot = numOf(j['rot'], 0),
      _size = numOf(j['size'], 1),
      _sx = numOf(j['sx'], 1),
      _sy = numOf(j['sy'], 1),
      _alpha = numOf(j['alpha'], 1).clamp(0, 1),
      _blur = math.max(numOf(j['blur'], 0), 0),
      _fill = j['fill'],
      _stroke = j['stroke'] == null ? null : colorOf(j['stroke']),
      _wide = numOf(j['sw'], 0.03),
      _blend = switch (j['blend']) {
        'multiply' => BlendMode.multiply,
        'screen' => BlendMode.screen,
        'add' => BlendMode.plus,
        _ => BlendMode.srcOver,
      },
      _flap = numOf(j['flap'], 0);

  final Path _path;
  final bool _onSkin;
  final double _x;
  final double _y;
  final double _z;
  final double _rot;
  final double _size;
  final double _sx;
  final double _sy;
  final double _alpha;
  final double _blur;
  final Object? _fill;
  final Color? _stroke;
  final double _wide;
  final BlendMode _blend;

  /// 날갯짓 (0 = 안 움직임): 한 바퀴에 두 번 폭이 이만큼 준다.
  final double _flap;

  late final Paint? _filled = _fillPaint();
  late final Paint? _lined = _stroke == null
      ? null
      : (Paint()
          ..color = _faded(_stroke)
          ..style = PaintingStyle.stroke
          ..strokeWidth = _wide
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..blendMode = _blend
          ..maskFilter = _softness);

  MaskFilter? get _softness => _blur <= 0
      ? null
      : MaskFilter.blur(BlurStyle.normal, _blur / math.max(_size.abs(), 1e-3) / 2);

  Color _faded(Color c) => c.withValues(alpha: c.a * _alpha);

  Paint? _fillPaint() {
    final b = _path.getBounds();
    final paint = Paint()
      ..blendMode = _blend
      ..maskFilter = _softness;
    List<double> even(int n) => [for (var i = 0; i < n; i++) i / math.max(1, n - 1)];
    switch (_fill) {
      case final String s:
        return paint..color = _faded(colorOf(s));
      case final List<Object?> l when l.length > 1:
        return paint
          ..shader = Gradient.linear(b.topCenter, b.bottomCenter + const Offset(0, 1e-4), [
            for (final x in l) _faded(colorOf(x)),
          ], even(l.length));
      case {'radial': final List<Object?> l} when l.length > 1:
        final long = math.max(b.longestSide, 1e-4);
        final (kx, ky) = (math.max(b.width, 1e-4) / long, math.max(b.height, 1e-4) / long);
        return paint
          ..shader = Gradient.radial(
            b.center,
            long / 2,
            [for (final x in l) _faded(colorOf(x))],
            even(l.length),
            TileMode.clamp,
            affine(kx, 0, 0, ky, b.center.dx * (1 - kx), b.center.dy * (1 - ky)),
          );
    }
    return null;
  }

  late final _SkinFrame? _frame = _onSkin ? _SkinFrame(_x, _y) : null;

  void paint(Canvas canvas, MeshFace f, double t) {
    canvas.save();
    if (_frame case final frame?) {
      final m = frame.on(f);
      if (m == null) {
        canvas.restore();
        return;
      }
      canvas.transform(m);
    } else {
      final h = f.head;
      final o = h.project(_x, _y, _z);
      canvas.transform(affine(h.xs[0], h.ys[0], h.xs[1], h.ys[1], o.dx, o.dy));
    }
    final open = 1 - _flap * (0.5 - 0.5 * math.cos(t * 4 * math.pi));
    canvas
      ..rotate(_rot)
      ..scale(_size * _sx * open, _size * _sy);
    // 곱하는 그림은 살 밝기를 저절로 따라간다.
    final shade = _blend == BlendMode.multiply ? null : f.shade;
    if (_filled case final p?) canvas.drawPath(_path, p..colorFilter = shade);
    if (_lined case final p?) canvas.drawPath(_path, p..colorFilter = shade);
    canvas.restore();
  }
}

/// 펼친 얼굴 그림의 한 자리 (u, v) 가 지금 화면 어디에 어떤 기울기로 있는지.
class _SkinFrame {
  new(double u, double v) : _o = _find(u, v), _a = _find(u + _d, v), _b = _find(u, v + _d);

  static const _d = 0.02;
  final _Spot? _o;
  final _Spot? _a;
  final _Spot? _b;

  /// 그 자리의 그리기 행렬 (단위 = 펼친 그림 전체). 얼굴이 돌아가 안 보이면 null.
  Float64List? on(MeshFace f) {
    final o = _o?.at(f);
    final a = _a?.at(f);
    final b = _b?.at(f);
    if (o == null || a == null || b == null) return null;
    final ax = (a - o) / _d;
    final ay = (b - o) / _d;
    if (ax.dx * ay.dy - ax.dy * ay.dx <= 0) return null;
    return affine(ax.dx, ax.dy, ay.dx, ay.dy, o.dx, o.dy);
  }

  static _Spot? _find(double u, double v) {
    for (var t = 0; t < meshTriangles.length; t += 3) {
      final a = meshTriangles[t];
      final b = meshTriangles[t + 1];
      final c = meshTriangles[t + 2];
      final (ax, ay) = (meshUv[a * 2], meshUv[a * 2 + 1]);
      final (bx, by) = (meshUv[b * 2] - ax, meshUv[b * 2 + 1] - ay);
      final (cx, cy) = (meshUv[c * 2] - ax, meshUv[c * 2 + 1] - ay);
      final d = bx * cy - by * cx;
      if (d.abs() < 1e-12) continue;
      final p = ((u - ax) * cy - (v - ay) * cx) / d;
      final q = (bx * (v - ay) - by * (u - ax)) / d;
      if (p >= -1e-6 && q >= -1e-6 && p + q <= 1 + 1e-6) return _Spot(a, b, c, p, q);
    }
    return null;
  }
}

class _Spot {
  const new(this.a, this.b, this.c, this.p, this.q);

  final int a;
  final int b;
  final int c;
  final double p;
  final double q;

  Offset at(MeshFace f) => f.at(a) * (1 - p - q) + f.at(b) * p + f.at(c) * q;
}
