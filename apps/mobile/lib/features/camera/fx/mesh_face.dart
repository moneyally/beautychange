import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/camera/fx/mesh_data.dart';
import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:beautychange/features/editor/live/face_warp.dart';

/// 효과를 붙일 입체 얼굴 하나 (그림 픽셀). 점 번호는 늘 '화면 왼쪽 눈 = 33' 쪽으로 맞춰 둔다 (뒤집힌 그림도 같은 자리).
class MeshFace {
  new _(this.x, this.y, this.z, this.size, this.patch) {
    _normals();
    final a = mid(33, 133);
    final b = mid(362, 263);
    eyeL = a;
    eyeR = b;
    e = math.max((b - a).distance, 1e-3);
    roll = (b - a).direction;
    head = HeadFit._(x, y);
  }

  /// [g] 에 표면 점이 있으면 그대로, 없으면(얼굴 점 부품을 못 켠 폰) 윤곽에 기준 얼굴을 맞춰 쓴다.
  static MeshFace? of(FaceGeometry g, Size size) {
    final m = g.mesh;
    if (m == null || m.length < count * 3) return _fromOutline(g, size);
    double px(int i) => m[i * 3] * size.width;
    double py(int i) => m[i * 3 + 1] * size.height;
    // 오른쪽(눈→눈) × 아래(이마→턱)가 거꾸로면 좌우가 뒤집힌 얼굴 → 짝이 되는 점으로 바꿔 읽는다.
    final across = Offset(px(263) - px(33), py(263) - py(33));
    final down = Offset(px(152) - px(10), py(152) - py(10));
    final flipped = across.dx * down.dy - across.dy * down.dx < 0;
    final (x, y, z) = (Float64List(count), Float64List(count), Float64List(count));
    for (var i = 0; i < count; i++) {
      final k = flipped ? meshMate[i] : i;
      x[i] = px(k);
      y[i] = py(k);
      z[i] = m[k * 3 + 2] * size.width;
    }
    final face = MeshFace._(x, y, z, size, g.patch);
    return face.e < 4 ? null : face;
  }

  static MeshFace? _fromOutline(FaceGeometry g, Size size) {
    if (g.leftEye.length < 3 || g.rightEye.length < 3) return null;
    Offset px(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
    var a = px(FaceGeometry.meanOf(g.leftEye));
    var b = px(FaceGeometry.meanOf(g.rightEye));
    if (a.dx > b.dx) (a, b) = (b, a);
    final e = (b - a).distance;
    if (e < 4) return null;
    final u = (b - a) / e;
    final v = Offset(-u.dy, u.dx);
    // 기준 얼굴의 점과 짝이 되는 자리들. 테두리는 가장 위·아래·왼쪽·오른쪽.
    final pairs = <(List<int>, Offset)>[
      (const [33, 133], a),
      (const [362, 263], b),
      if (g.noseBottom.isNotEmpty) (const [98, 2, 327], px(FaceGeometry.meanOf(g.noseBottom))),
      if (g.upperLip.isNotEmpty) (const [0, 40, 270], px(FaceGeometry.meanOf(g.upperLip))),
      if (g.mouth.isNotEmpty) (const [17, 91, 321], px(FaceGeometry.meanOf(g.mouth))),
    ];
    final oval = [for (final p in g.oval) px(p)];
    if (oval.length >= 8) {
      double along(Offset p, Offset d) => (p.dx - a.dx) * d.dx + (p.dy - a.dy) * d.dy;
      Offset end(Offset d) => oval.reduce((p, q) => along(p, d) >= along(q, d) ? p : q);
      pairs.addAll([
        (const [10], end(-v)),
        (const [152], end(v)),
        (const [234, 127], end(-u)),
        (const [454, 356], end(u)),
      ]);
    }
    final fit = HeadFit._pairs(pairs, a, b);
    final (x, y, z) = (Float64List(count), Float64List(count), Float64List(count));
    for (var i = 0; i < count; i++) {
      final (cx, cy, cz) = (meshCanon[i * 3], meshCanon[i * 3 + 1], meshCanon[i * 3 + 2]);
      final p = fit.project(cx, cy, cz);
      x[i] = p.dx;
      y[i] = p.dy;
      z[i] = -fit.scale * (fit.r2.$1 * cx + fit.r2.$2 * cy + fit.r2.$3 * cz);
    }
    return MeshFace._(x, y, z, size, g.patch);
  }

  /// 표면 점 수 (눈동자 10개는 안 쓴다).
  static const count = 468;

  final Float64List x;
  final Float64List y;
  final Float64List z;
  final Size size;
  final FacePatch? patch;

  /// 점마다 겉면이 보는 쪽 (z 가 클수록 카메라를 본다).
  final Float64List nx = Float64List(count);
  final Float64List ny = Float64List(count);
  final Float64List nz = Float64List(count);

  late final Offset eyeL;
  late final Offset eyeR;

  /// 두 눈 사이 (픽셀) = 효과 크기의 단위.
  late final double e;
  late final double roll;
  late final HeadFit head;

  /// 얼굴에 닿는 빛 (0.35~1). 어두운 방에서 하얀 테·진주·귀가 제 색 그대로면 혼자 떠서 오려 붙인 것 같다 →
  /// 그리는 것의 색에 이만큼 곱한다. 밝은 얼굴(살 밝기 0.62 위)에서는 1 = 만든 색 그대로.
  late final double lit = () {
    final p = patch;
    if (p == null) return 1.0;
    final l = [
      for (final i in const [50, 280, 6, 197, 199, 101, 330]) p.at(x[i], y[i], size).$1,
    ]..sort();
    return (0.35 + 0.65 * l[l.length ~/ 2] / 0.62).clamp(0.35, 1.0);
  }();

  /// [lit] 을 붓에 거는 것 (밝으면 null).
  late final ColorFilter? shade = lit > 0.98
      ? null
      : ColorFilter.mode(Color.from(alpha: 1, red: lit, green: lit, blue: lit), BlendMode.modulate);

  Offset at(int i) => Offset(x[i], y[i]);
  Offset mid(int i, int j) => Offset((x[i] + x[j]) / 2, (y[i] + y[j]) / 2);

  /// [o] 에서 얼굴 기울기대로 (가로, 세로) 만큼. 단위 = 눈 사이.
  Offset off(Offset o, double dx, double dy) =>
      o +
      Offset(dx * math.cos(roll) - dy * math.sin(roll), dx * math.sin(roll) + dy * math.cos(roll)) *
          e;

  void _normals() {
    for (var t = 0; t < meshTriangles.length; t += 3) {
      final a = meshTriangles[t];
      final b = meshTriangles[t + 1];
      final c = meshTriangles[t + 2];
      final (ux, uy, uz) = (x[b] - x[a], y[b] - y[a], z[b] - z[a]);
      final (vx, vy, vz) = (x[c] - x[a], y[c] - y[a], z[c] - z[a]);
      final qx = uy * vz - uz * vy;
      final qy = uz * vx - ux * vz;
      final qz = ux * vy - uy * vx;
      for (final i in [a, b, c]) {
        nx[i] += qx;
        ny[i] += qy;
        nz[i] += qz;
      }
    }
    // 코끝이 앞을 보게 (어느 쪽이 앞인지는 삼각형 도는 방향에 달렸다).
    final sign = nz[4] < 0 ? -1.0 : 1.0;
    for (var i = 0; i < count; i++) {
      final l = sign / (math.sqrt(nx[i] * nx[i] + ny[i] * ny[i] + nz[i] * nz[i]) + 1e-9);
      nx[i] *= l;
      ny[i] *= l;
      nz[i] *= l;
    }
  }
}

/// 머리 자세 하나: 기준 얼굴(단위 = 눈 사이)을 화면으로 옮기는 식. 귀·링·안경은 점 하나가 아니라 이것에 붙인다
/// — 점마다 붙이면 찌그러지고 떨린다.
class HeadFit {
  new _(Float64List px, Float64List py) {
    for (var r = 0; r < 4; r++) {
      var a = 0.0;
      var b = 0.0;
      for (var i = 0; i < MeshFace.count; i++) {
        final w = _pinv[r * MeshFace.count + i];
        a += w * px[i];
        b += w * py[i];
      }
      xs[r] = a;
      ys[r] = b;
    }
    _stiffen();
  }

  /// 몇 안 되는 짝으로 맞춘다. 깊이 쪽은 흔들리기 쉬워서 정면 쪽으로 살짝 당긴다.
  new _pairs(List<(List<int>, Offset)> pairs, Offset eyeL, Offset eyeR) {
    final e = (eyeR - eyeL).distance;
    final a = [for (var r = 0; r < 4; r++) Float64List(6)];
    for (final (ids, at) in pairs) {
      final p = [0.0, 0.0, 0.0, 1.0];
      for (final i in ids) {
        for (var k = 0; k < 3; k++) {
          p[k] += meshCanon[i * 3 + k] / ids.length;
        }
      }
      for (var r = 0; r < 4; r++) {
        for (var k = 0; k < 4; k++) {
          a[r][k] += p[r] * p[k];
        }
        a[r][4] += p[r] * at.dx / e;
        a[r][5] += p[r] * at.dy / e;
      }
    }
    a[2][2] += 0.25;
    for (var p = 0; p < 4; p++) {
      a[p][p] += 1e-6;
      final d = a[p][p];
      for (var k = 0; k < 6; k++) {
        a[p][k] /= d;
      }
      for (var r = 0; r < 4; r++) {
        if (r == p) continue;
        final f = a[r][p];
        for (var k = 0; k < 6; k++) {
          a[r][k] -= f * a[p][k];
        }
      }
    }
    for (var r = 0; r < 4; r++) {
      xs[r] = a[r][4] * e;
      ys[r] = a[r][5] * e;
    }
    _stiffen();
  }

  void _stiffen() {
    // 단단한 자세: 두 줄을 서로 곧고 같은 길이로 (표정이나 카메라 휨이 안경을 찌그러뜨리지 않게).
    final (ax, ay, az) = (xs[0], xs[1], xs[2]);
    final (bx, by, bz) = (ys[0], ys[1], ys[2]);
    final aa = ax * ax + ay * ay + az * az;
    final bb = bx * bx + by * by + bz * bz;
    final ab = ax * bx + ay * by + az * bz;
    // 2×2 의 거꾸로 제곱근으로 고르게 편다 (한쪽으로 치우치지 않게 — 특이값 나누기와 같은 답).
    final det = math.sqrt(math.max(aa * bb - ab * ab, 1e-9));
    final tr = math.sqrt(aa + bb + 2 * det);
    final k = 1 / (det * tr);
    final (m00, m01, m11) = ((bb + det) * k, -ab * k, (aa + det) * k);
    scale = tr / 2;
    r0 = (m00 * ax + m01 * bx, m00 * ay + m01 * by, m00 * az + m01 * bz);
    r1 = (m01 * ax + m11 * bx, m01 * ay + m11 * by, m01 * az + m11 * bz);
    r2 = (
      r0.$2 * r1.$3 - r0.$3 * r1.$2,
      r0.$3 * r1.$1 - r0.$1 * r1.$3,
      r0.$1 * r1.$2 - r0.$2 * r1.$1,
    );
  }

  /// 화면 x = xs · (x, y, z, 1), 화면 y = ys · (x, y, z, 1).
  final Float64List xs = Float64List(4);
  final Float64List ys = Float64List(4);

  /// 단단한 자세의 배율과 세 축 (r2 = 카메라 쪽).
  late final double scale;
  late final (double, double, double) r0;
  late final (double, double, double) r1;
  late final (double, double, double) r2;

  Offset project(double x, double y, double z) =>
      Offset(xs[0] * x + xs[1] * y + xs[2] * z + xs[3], ys[0] * x + ys[1] * y + ys[2] * z + ys[3]);

  /// 기준 얼굴은 늘 같으니 푸는 식도 한 번만 구한다: (AᵀA)⁻¹Aᵀ.
  static final Float64List _pinv = _solve();
  static Float64List _solve() {
    const n = MeshFace.count;
    double c(int i, int k) => k == 3 ? 1 : meshCanon[i * 3 + k];
    final a = [
      for (var r = 0; r < 4; r++)
        [
          for (var k = 0; k < 4; k++)
            Iterable.generate(n, (i) => c(i, r) * c(i, k)).reduce((p, q) => p + q),
          for (var k = 0; k < 4; k++) (r == k ? 1 : 0).toDouble(),
        ],
    ];
    for (var p = 0; p < 4; p++) {
      final d = a[p][p];
      for (var k = 0; k < 8; k++) {
        a[p][k] /= d;
      }
      for (var r = 0; r < 4; r++) {
        if (r == p) continue;
        final f = a[r][p];
        for (var k = 0; k < 8; k++) {
          a[r][k] -= f * a[p][k];
        }
      }
    }
    final out = Float64List(4 * n);
    for (var r = 0; r < 4; r++) {
      for (var i = 0; i < n; i++) {
        var s = 0.0;
        for (var k = 0; k < 4; k++) {
          s += a[r][4 + k] * c(i, k);
        }
        out[r * n + i] = s;
      }
    }
    return out;
  }
}
