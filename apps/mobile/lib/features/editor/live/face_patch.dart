import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// 얼굴 둘레의 작은 지도 (ADR 0062): 자리마다 카메라 밝기와 '살로 보이는 정도'.
///
/// 글리터는 살 위에만 있어야 한다 — 앞머리·손·마스크 위에 떠 있으면 바로 가짜 티가 난다. 머리카락을 가르는 큰 모델은
/// 매 장면 돌리기엔 무거워서, 그 사람 볼·코 색과 견준다 (어두운 머리카락은 잘 갈리고, 살색에 가까운 머리는 못 가른다).
class FacePatch {
  const new(this.box, this.light, this.skin);

  /// [mesh] (x, y, z…)의 얼굴 자리를 [colorAt](0~1 자리 → r, g, b 0~255)로 잰다.
  factory of(Float32List mesh, (int, int, int) Function(double x, double y) colorAt) {
    var (l, t, r, b) = (1.0, 1.0, 0.0, 0.0);
    for (var i = 0; i < mesh.length; i += 3) {
      l = math.min(l, mesh[i]);
      r = math.max(r, mesh[i]);
      t = math.min(t, mesh[i + 1]);
      b = math.max(b, mesh[i + 1]);
    }
    // 안경다리가 지나는 관자놀이까지.
    final out = (r - l) * 0.12;
    l -= out;
    r += out;
    final box = Rect.fromLTRB(l, t, r, b);
    // 그 사람의 살색: 볼·코·턱 둘레 점 가운데값 (한두 점이 가려져도 안 흔들리게).
    final refs = [
      for (final i in _refs)
        if (mesh[i * 3] case final x when x > 0 && x < 1)
          if (mesh[i * 3 + 1] case final y when y > 0 && y < 1) _ycc(colorAt(x, y)),
    ];
    final light = Uint8List(side * side);
    final skin = Uint8List(side * side);
    if (refs.isEmpty) return FacePatch(box, light..fillRange(0, light.length, 160), skin);
    double mid(double Function((double, double, double) c) of) {
      final v = [for (final c in refs) of(c)]..sort();
      return v[v.length ~/ 2];
    }

    final (ry, rb, rr) = (mid((c) => c.$1), mid((c) => c.$2), mid((c) => c.$3));
    // 눈썹보다 위(이마)는 앞머리가 덮는 자리라 더 깐깐하게 본다 — 밝게 물들인 머리는 살과 색이 비슷하다.
    final browX = (mesh[105 * 3] + mesh[334 * 3]) / 2;
    final browY = (mesh[105 * 3 + 1] + mesh[334 * 3 + 1]) / 2;
    final downX = mesh[152 * 3] - mesh[10 * 3];
    final downY = mesh[152 * 3 + 1] - mesh[10 * 3 + 1];
    final tall = math.max(downX * downX + downY * downY, 1e-9);
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final px = l + (x + 0.5) / side * box.width;
        final py = t + (y + 0.5) / side * box.height;
        if (px <= 0 || py <= 0 || px >= 1 || py >= 1) continue;
        final (cy, cb, cr) = _ycc(colorAt(px, py));
        final i = y * side + x;
        light[i] = cy.round().clamp(0, 255);
        final far = math.sqrt((cb - rb) * (cb - rb) + (cr - rr) * (cr - rr));
        final up = -((px - browX) * downX + (py - browY) * downY) / tall;
        final strict = _ss(-0.06, 0.04, up);
        final w =
            _ss(0.40 + 0.24 * strict, 0.66 + 0.18 * strict, cy / math.max(ry, 1)) *
            (1 - _ss(16 - 9 * strict, 34 - 18 * strict, far));
        skin[i] = (w * 255).round();
      }
    }
    return FacePatch(box, light, skin);
  }

  /// 지도가 덮는 자리 (그림 0~1). 좌우를 뒤집으면 왼쪽이 오른쪽보다 커질 수 있다.
  final Rect box;
  final Uint8List light;
  final Uint8List skin;

  static const side = 64;

  /// 볼 여섯 · 콧등 · 코끝 · 턱.
  static const _refs = [50, 101, 118, 280, 330, 347, 6, 197, 4, 199, 36, 266];

  static (double, double, double) _ycc((int, int, int) c) {
    final (r, g, b) = c;
    final y = 0.299 * r + 0.587 * g + 0.114 * b;
    return (y, 0.564 * (b - y), 0.713 * (r - y));
  }

  /// 그림 [size] 픽셀 자리의 (밝기 0~1, 살 0~1).
  (double, double) at(double x, double y, Size size) {
    final u = (x / size.width - box.left) / box.width * side;
    final v = (y / size.height - box.top) / box.height * side;
    if (!u.isFinite || !v.isFinite) return (0.6, 1);
    final i = v.floor().clamp(0, side - 1) * side + u.floor().clamp(0, side - 1);
    return (light[i] / 255, skin[i] / 255);
  }

  /// 둘레까지 고르게 본 살 정도 (0~1). 지도 밖은 0.
  double softSkin(double x, double y, Size size) {
    final u = ((x / size.width - box.left) / box.width * side).floor();
    final v = ((y / size.height - box.top) / box.height * side).floor();
    if (u < 0 || v < 0 || u >= side || v >= side) return 0;
    var sum = 0;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        sum += skin[(v + dy).clamp(0, side - 1) * side + (u + dx).clamp(0, side - 1)];
      }
    }
    return sum / 9 / 255;
  }

  /// 그림을 자르거나 뒤집을 때 같이 옮긴다.
  FacePatch mapped(Offset Function(Offset p) f) =>
      FacePatch(_corners(f(box.topLeft), f(box.bottomRight)), light, skin);
}

double _ss(double a, double b, double x) {
  final t = ((x - a) / (b - a)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// 뒤집힌 방향을 지킨 네모 (Rect.fromPoints 는 늘 바로 세워 버린다).
Rect _corners(Offset a, Offset b) => Rect.fromLTRB(a.dx, a.dy, b.dx, b.dy);
