import 'dart:math' as math;
import 'dart:ui' show Offset, Size;

import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable;

/// 사진 속 얼굴 하나의 윤곽 (바로 세운 사진 기준 0~1). ML Kit 얼굴 윤곽(face·leftEye·rightEye)에서 온다.
@immutable
class FaceGeometry {
  const new({required this.oval, required this.leftEye, required this.rightEye});

  /// 얼굴 테두리 점들 (순서는 쓰지 않는다 — 각도로 고른다).
  final List<Offset> oval;
  final List<Offset> leftEye;
  final List<Offset> rightEye;

  bool get usable => oval.length >= 8 && leftEye.length >= 3 && rightEye.length >= 3;

  static Offset _mean(List<Offset> ps) {
    var x = 0.0;
    var y = 0.0;
    for (final p in ps) {
      x += p.dx;
      y += p.dy;
    }
    return Offset(x / ps.length, y / ps.length);
  }

  Offset get center => _mean(oval);
  Offset get leftEyeCenter => _mean(leftEye);
  Offset get rightEyeCenter => _mean(rightEye);

  @override
  bool operator ==(Object other) =>
      other is FaceGeometry &&
      _listEq(other.oval, oval) &&
      _listEq(other.leftEye, leftEye) &&
      _listEq(other.rightEye, rightEye);

  @override
  int get hashCode => Object.hash(Object.hashAll(oval), Object.hashAll(leftEye), Object.hashAll(rightEye));

  static bool _listEq(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 얼굴형 값 (계획에서 읽음). slim·small·vline·eyes 0~1, chin·width -1~1.
typedef Reshape = ({double slim, double small, double chin, double vline, double width, double eyes});

const Reshape noReshape = (slim: 0, small: 0, chin: 0, vline: 0, width: 0, eyes: 0);

/// 실시간 렌더러가 그리는 얼굴형 도구.
const reshapeTools = {
  'face.shape.slim',
  'face.shape.small',
  'face.chin.length',
  'face.jaw.vline',
  'face.width',
  'face.eyes.size',
};

Reshape reshapeOf(RenderPlan plan) {
  var r = noReshape;
  double unit(Object? v) => (((v as num?) ?? 0) / 100).clamp(0.0, 1.0);
  double half(Object? v) => (((v as num?) ?? 0) / 50).clamp(-1.0, 1.0);
  for (final s in plan.steps) {
    final a = s.params['amount'];
    r = switch (s.tool.id) {
      'face.shape.slim' => (slim: unit(a), small: r.small, chin: r.chin, vline: r.vline, width: r.width, eyes: r.eyes),
      'face.shape.small' => (slim: r.slim, small: unit(a), chin: r.chin, vline: r.vline, width: r.width, eyes: r.eyes),
      'face.chin.length' => (slim: r.slim, small: r.small, chin: half(a), vline: r.vline, width: r.width, eyes: r.eyes),
      'face.jaw.vline' => (slim: r.slim, small: r.small, chin: r.chin, vline: unit(a), width: r.width, eyes: r.eyes),
      'face.width' => (slim: r.slim, small: r.small, chin: r.chin, vline: r.vline, width: half(a), eyes: r.eyes),
      'face.eyes.size' => (slim: r.slim, small: r.small, chin: r.chin, vline: r.vline, width: r.width, eyes: unit(a)),
      _ => r,
    };
  }
  return r;
}

/// 국소 휘기 하나 (픽셀 좌표). 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다 (역방향 사상).
/// 키우기·줄이기는 Gustafsson, "Interactive Image Warping" (1993) 4.4.2 식 그대로.
/// 옮기기는 4.4.1 식 대신 부드러운 종 모양을 쓴다 — 4.4.1 은 옮기는 양이 반경보다 아주 작으면(얼굴형이 그렇다)
/// 원 가장자리 얇은 띠에서 한꺼번에 변해 그림이 접힌다 (실제 사진으로 재 봄: 하나만 걸어도 접힘, ADR 0018).
sealed class LocalWarp {
  const new();

  /// 결과 픽셀 [x] 가 가져올 원본 위치.
  Offset source(Offset x);
}

/// 중심 [c] 둘레를 [d] 만큼 옮긴다 (반경 [r] 안만). u = x − (1 − |x−c|²/r²)² · d.
/// 기울기 최댓값이 |d|·8/(3√3·r) 라서 |d| < 0.65·r 이면 접히지 않는다 → [maxMoveRatio] 로 막는다.
final class TranslateWarp extends LocalWarp {
  const new(this.c, this.d, this.r);

  final Offset c;
  final Offset d;
  final double r;

  @override
  Offset source(Offset x) {
    final q = (x - c).distanceSquared / (r * r);
    if (q >= 1) return x;
    final w = (1 - q) * (1 - q);
    return x - d * w;
  }
}

/// 중심 [c] 둘레를 키우거나(a>0) 줄인다(a<0). 원본 거리 = (1 − (ρ/r − 1)²·a)·ρ.
final class ScaleWarp extends LocalWarp {
  const new(this.c, this.a, this.r);

  final Offset c;
  final double a;
  final double r;

  @override
  Offset source(Offset x) {
    final v = x - c;
    final rho = v.distance;
    if (rho >= r || rho == 0) return x;
    final t = rho / r - 1;
    return c + v * (1 - t * t * a);
  }
}

/// 휘기 목록을 결과 픽셀에 거꾸로 적용 (나중에 건 휘기의 역을 먼저) = 차례로 건 휘기의 정확한 역.
Offset warpSource(Offset x, List<LocalWarp> warps) {
  var u = x;
  for (var i = warps.length - 1; i >= 0; i--) {
    u = warps[i].source(u);
  }
  return u;
}

/// 한 얼굴에 쓸 휘기 최대 개수 (셰이더 칸 수와 같다).
const maxTranslateWarps = 9;

/// 옮기는 양 상한 (반경 대비). 0.65 를 넘으면 접힌다 — 여유를 두고 0.5.
const maxMoveRatio = 0.5;

/// 키우기·줄이기 세기 상한. |a| < 1 이면 접히지 않는다 (g'(ρ) ≥ 1 − |a|).
const maxScaleAmount = 0.9;
const maxScaleWarps = 3;

/// 얼굴 하나 + 값 → 휘기들 (픽셀 좌표, [size] = 그릴 그림 크기). 옮기기 먼저, 그다음 키우기·줄이기.
///
/// 점은 ML Kit 순서에 기대지 않고 얼굴 중심에서 본 각도로 고른다 (아래쪽 0° = 턱 끝).
/// 세기는 얼굴 폭 비율 — 큰 얼굴·작은 얼굴, 미리보기·원본 크기와 상관없이 같은 모양이 된다.
({List<TranslateWarp> moves, List<ScaleWarp> scales}) faceWarps(
  FaceGeometry face,
  Reshape v,
  Size size,
) {
  final moves = <TranslateWarp>[];
  final scales = <ScaleWarp>[];
  if (!face.usable || v == noReshape) return (moves: moves, scales: scales);
  Offset px(Offset p) => Offset(p.dx * size.width, p.dy * size.height);
  final oval = [for (final p in face.oval) px(p)];
  final c = px(face.center);

  // 얼굴 축: 가로 = 두 눈을 잇는 방향, 아래 = 그에 수직이면서 눈에서 멀어지는 쪽(턱 쪽).
  // 고개가 기울어져도 턱·볼·눈을 제자리로 고른다. 눈 순서(ML Kit 의 왼쪽·오른쪽)에는 기대지 않는다.
  final eyeL = px(face.leftEyeCenter);
  final eyeR = px(face.rightEyeCenter);
  var ax = eyeR - eyeL;
  if (ax.distance == 0) ax = const Offset(1, 0);
  ax = ax / ax.distance;
  var down = Offset(-ax.dy, ax.dx);
  final eyesMid = (eyeL + eyeR) / 2;
  final toChin = c - eyesMid;
  if (toChin.dx * down.dx + toChin.dy * down.dy < 0) down = -down;
  // 화면 오른쪽(+x 쪽)이 가로 +가 되게 — 각도 부호(±)를 사진 방향 그대로 쓰려고.
  if (ax.dx < 0 || (ax.dx == 0 && ax.dy < 0)) ax = -ax;

  double along(Offset v, Offset axis) => v.dx * axis.dx + v.dy * axis.dy;
  var minX = double.infinity;
  var maxX = -double.infinity;
  var minY = double.infinity;
  var maxY = -double.infinity;
  for (final p in oval) {
    final x = along(p - c, ax);
    final y = along(p - c, down);
    minX = math.min(minX, x);
    maxX = math.max(maxX, x);
    minY = math.min(minY, y);
    maxY = math.max(maxY, y);
  }
  final w = maxX - minX;
  final h = maxY - minY;
  if (w <= 0 || h <= 0) return (moves: moves, scales: scales);

  // 얼굴 축으로 본 각도(아래 = 0°, 가로 + 쪽 = +)의 테두리 자리. 양옆 두 점을 각도 비율로 잇는다
  // (윤곽 점은 10° 남짓 간격 — 가장 가까운 점 하나만 고르면 고개 기울기에 따라 고르는 점이 바뀐다).
  final angles = [for (final p in oval) math.atan2(along(p - c, ax), along(p - c, down))];
  double gap(double a, double b) {
    var d = a - b;
    while (d > math.pi) {
      d -= 2 * math.pi;
    }
    while (d < -math.pi) {
      d += 2 * math.pi;
    }
    return d;
  }

  Offset at(double deg) {
    final want = deg * math.pi / 180;
    int? lo;
    int? hi;
    var loD = -double.infinity;
    var hiD = double.infinity;
    for (var i = 0; i < oval.length; i++) {
      final d = gap(angles[i], want);
      if (d <= 0 && d > loD) {
        loD = d;
        lo = i;
      }
      if (d >= 0 && d < hiD) {
        hiD = d;
        hi = i;
      }
    }
    if (lo == null) return oval[hi!];
    if (hi == null || hiD - loD == 0) return oval[lo];
    final t = -loD / (hiD - loD);
    return Offset.lerp(oval[lo], oval[hi], t)!;
  }

  void move(Offset p, Offset d, double r) {
    if (d == Offset.zero || moves.length >= maxTranslateWarps) return;
    final cap = r * maxMoveRatio;
    moves.add(TranslateWarp(p, d.distance > cap ? d * (cap / d.distance) : d, r));
  }

  // 점 p 의 가로 거리(얼굴 가운데에서)만큼 가로 축으로 [k] 배 옮긴다 (+ = 바깥, − = 안).
  Offset sideways(Offset p, double k) => ax * (along(p - c, ax) * k);

  // 갸름하게: 아래 볼(±50°)을 얼굴 가운데 쪽으로.
  if (v.slim > 0) {
    for (final deg in [50.0, -50.0]) {
      final p = at(deg);
      move(p, sideways(p, -0.22 * v.slim), w * 0.32);
    }
  }
  // V라인: 턱 옆(±28°)을 턱 끝 쪽(안쪽·조금 아래)으로.
  if (v.vline > 0) {
    for (final deg in [28.0, -28.0]) {
      final p = at(deg);
      move(p, sideways(p, -0.28 * v.vline) + down * (h * 0.02 * v.vline), w * 0.24);
    }
  }
  // 얼굴 폭: 광대 높이(±85°)를 안(−)·밖(+)으로.
  if (v.width != 0) {
    for (final deg in [85.0, -85.0]) {
      final p = at(deg);
      move(p, sideways(p, 0.10 * v.width), w * 0.35);
    }
  }
  // 턱 길이: 턱 끝(0°)을 아래(+)·위(−)로.
  if (v.chin != 0) {
    final p = at(0);
    move(p, down * (h * 0.06 * v.chin), w * 0.3);
  }
  // 얼굴 작게: 얼굴 전체를 가운데로 조금 줄인다.
  if (v.small > 0) {
    scales.add(ScaleWarp(c, (-0.25 * v.small).clamp(-maxScaleAmount, maxScaleAmount), math.max(w, h) * 0.75));
  }
  // 눈 크게: 눈마다 키운다. 반경 = 눈 폭(얼굴 가로 축으로 잰 것).
  if (v.eyes > 0) {
    for (final eye in [face.leftEye, face.rightEye]) {
      final center = px(FaceGeometry._mean(eye));
      var e0 = double.infinity;
      var e1 = -double.infinity;
      for (final q in eye) {
        final x = along(px(q) - center, ax);
        e0 = math.min(e0, x);
        e1 = math.max(e1, x);
      }
      final r = math.max(e1 - e0, 1).toDouble();
      if (scales.length < maxScaleWarps) scales.add(ScaleWarp(center, (0.35 * v.eyes).clamp(-maxScaleAmount, maxScaleAmount), r));
    }
  }
  return (moves: moves, scales: scales);
}

/// 그릴 순서대로 (옮기기 → 키우기·줄이기).
List<LocalWarp> orderedWarps(({List<TranslateWarp> moves, List<ScaleWarp> scales}) w) => [
  ...w.moves,
  ...w.scales,
];
