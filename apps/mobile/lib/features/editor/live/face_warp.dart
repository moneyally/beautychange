import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Rect, Size;

import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;

/// 사진에서 찾은 잡티 하나 (바로 세운 그림 0~1). [r] 은 그림 짧은 변에 대한 반지름 비율,
/// [score] 는 둘레보다 얼마나 진·붉은가 (0~1, 클수록 또렷한 잡티).
/// [dirs] 는 덮을 피부를 가져올 방향 (여덟 방향 중 맨 피부인 쪽, 비트 i = 오른쪽부터 시계 방향 45°×i). 0 이면 네 대각선.
@immutable
class Blemish {
  const new(this.x, this.y, this.r, this.score, {this.dirs = 0});

  final double x;
  final double y;
  final double r;
  final double score;
  final int dirs;

  @override
  bool operator ==(Object other) =>
      other is Blemish &&
      other.x == x &&
      other.y == y &&
      other.r == r &&
      other.score == score &&
      other.dirs == dirs;

  @override
  int get hashCode => Object.hash(x, y, r, score, dirs);
}

/// 사진 속 얼굴 하나의 윤곽 (바로 세운 사진 기준 0~1). ML Kit 얼굴 윤곽(face·leftEye·rightEye)에서 온다.
@immutable
class FaceGeometry {
  const new({
    required this.oval,
    required this.leftEye,
    required this.rightEye,
    this.mouth = const [],
    this.upperLip = const [],
    this.leftBrow = const [],
    this.rightBrow = const [],
    this.noseBottom = const [],
    this.leftCheek = const [],
    this.rightCheek = const [],
    this.innerUpperLip = const [],
    this.innerLowerLip = const [],
    this.leftBrowBottom = const [],
    this.rightBrowBottom = const [],
    this.lipsCovered = false,
    this.teeth,
    this.blemishes = const [],
  });

  /// 얼굴 테두리 점들 (순서는 쓰지 않는다 — 각도로 고른다).
  final List<Offset> oval;
  final List<Offset> leftEye;
  final List<Offset> rightEye;

  /// 아랫입술 아래 선 (ML Kit lowerLipBottom). 턱 길이가 입술을 건드리지 않게 — 없으면 얼굴 높이로 짐작한다.
  final List<Offset> mouth;

  /// 얼굴 효과(ADR 0034)가 쓰는 나머지 윤곽: 윗입술 위 선·눈썹 윗선·코 아래 선·볼 점 (ML Kit 볼 윤곽은 점 하나). 없으면 빈 목록 — 효과가 짐작한다.
  final List<Offset> upperLip;
  final List<Offset> leftBrow;
  final List<Offset> rightBrow;
  final List<Offset> noseBottom;
  final List<Offset> leftCheek;
  final List<Offset> rightCheek;

  /// 화장(ADR 0035)이 쓰는 안쪽 선: 윗입술 아래 선·아랫입술 위 선(ML Kit upperLipBottom·lowerLipTop),
  /// 눈썹 아랫선(*EyebrowBottom). 입술 = 바깥 − 안쪽, 치아 = 안쪽 두 선 사이, 눈썹 = 윗선 + 아랫선.
  final List<Offset> innerUpperLip;
  final List<Offset> innerLowerLip;
  final List<Offset> leftBrowBottom;
  final List<Offset> rightBrowBottom;

  /// 입술이 손·물건에 가려졌나 (사진 색으로 잰 것, [withLipsCovered]). 가려졌으면 립을 그리지 않는다.
  final bool lipsCovered;

  /// 사진에서 보이는 치아 자리 (치아 미백이 칠할 곳). 입을 다물었거나 치아가 안 보이면 null → 치아 미백 숨김.
  final TeethMask? teeth;

  /// 사진에서 찾은 잡티 자리 (잡티 자동 지우기가 쓴다, live_heal.dart blemishesIn). 얼굴을 찾을 때 한 번.
  final List<Blemish> blemishes;

  FaceGeometry withLipsCovered(bool covered) => withMarks(lipsCovered: covered);

  /// 사진 색으로 잰 표시를 붙인 것 (얼굴을 찾을 때 한 번, FaceStore).
  FaceGeometry withMarks({bool? lipsCovered, TeethMask? teeth, List<Blemish>? blemishes}) =>
      FaceGeometry(
        oval: oval,
        leftEye: leftEye,
        rightEye: rightEye,
        mouth: mouth,
        upperLip: upperLip,
        leftBrow: leftBrow,
        rightBrow: rightBrow,
        noseBottom: noseBottom,
        leftCheek: leftCheek,
        rightCheek: rightCheek,
        innerUpperLip: innerUpperLip,
        innerLowerLip: innerLowerLip,
        leftBrowBottom: leftBrowBottom,
        rightBrowBottom: rightBrowBottom,
        lipsCovered: lipsCovered ?? this.lipsCovered,
        teeth: teeth ?? this.teeth,
        blemishes: blemishes ?? this.blemishes,
      );

  bool get usable => oval.length >= 8 && leftEye.length >= 3 && rightEye.length >= 3;

  /// 점들의 가운데.
  static Offset meanOf(List<Offset> ps) => _mean(ps);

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
      _listEq(other.rightEye, rightEye) &&
      _listEq(other.mouth, mouth) &&
      _listEq(other.upperLip, upperLip) &&
      _listEq(other.leftBrow, leftBrow) &&
      _listEq(other.rightBrow, rightBrow) &&
      _listEq(other.noseBottom, noseBottom) &&
      _listEq(other.leftCheek, leftCheek) &&
      _listEq(other.rightCheek, rightCheek) &&
      _listEq(other.innerUpperLip, innerUpperLip) &&
      _listEq(other.innerLowerLip, innerLowerLip) &&
      _listEq(other.leftBrowBottom, leftBrowBottom) &&
      _listEq(other.rightBrowBottom, rightBrowBottom) &&
      other.lipsCovered == lipsCovered &&
      other.teeth == teeth &&
      listEquals(other.blemishes, blemishes);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(oval),
    Object.hashAll(leftEye),
    Object.hashAll(rightEye),
    Object.hashAll(mouth),
    Object.hashAll([
      ...upperLip,
      ...leftBrow,
      ...rightBrow,
      ...noseBottom,
      ...leftCheek,
      ...rightCheek,
      ...innerUpperLip,
      ...innerLowerLip,
      ...leftBrowBottom,
      ...rightBrowBottom,
    ]),
    Object.hashAll(blemishes),
  );

  static bool _listEq(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 치아 자리 격자: [box](원본 0~1) 를 [cols]×[rows] 칸으로 나눠 칸마다 치아인 정도 0~255.
@immutable
class TeethMask {
  const new(this.box, this.cols, this.rows, this.alpha);

  final Rect box;
  final int cols;
  final int rows;
  final Uint8List alpha;

  @override
  bool operator ==(Object other) =>
      other is TeethMask &&
      other.box == box &&
      other.cols == cols &&
      other.rows == rows &&
      listEquals(other.alpha, alpha);

  @override
  int get hashCode => Object.hash(box, cols, rows, Object.hashAll(alpha));
}

/// 얼굴형 값 (계획에서 읽음). slim·small·vline·eyes 0~1, chin·width -1~1.
typedef Reshape = ({
  double slim,
  double small,
  double chin,
  double vline,
  double width,
  double eyes,
});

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

/// 계획에서 얼굴형 값. [face] 면 그 얼굴에 보이는 값 (모두 + 그 얼굴에만 건 것, ADR 0037).
Reshape reshapeOf(RenderPlan plan, {int? face}) {
  var r = noReshape;
  double unit(Object? v) => (((v as num?) ?? 0) / 100).clamp(0.0, 1.0);
  double half(Object? v) => (((v as num?) ?? 0) / 50).clamp(-1.0, 1.0);
  for (final s in plan.stepsFor(face)) {
    final a = s.params['amount'];
    r = switch (s.tool.id) {
      'face.shape.slim' => (
        slim: unit(a),
        small: r.small,
        chin: r.chin,
        vline: r.vline,
        width: r.width,
        eyes: r.eyes,
      ),
      'face.shape.small' => (
        slim: r.slim,
        small: unit(a),
        chin: r.chin,
        vline: r.vline,
        width: r.width,
        eyes: r.eyes,
      ),
      'face.chin.length' => (
        slim: r.slim,
        small: r.small,
        chin: half(a),
        vline: r.vline,
        width: r.width,
        eyes: r.eyes,
      ),
      'face.jaw.vline' => (
        slim: r.slim,
        small: r.small,
        chin: r.chin,
        vline: unit(a),
        width: r.width,
        eyes: r.eyes,
      ),
      'face.width' => (
        slim: r.slim,
        small: r.small,
        chin: r.chin,
        vline: r.vline,
        width: half(a),
        eyes: r.eyes,
      ),
      'face.eyes.size' => (
        slim: r.slim,
        small: r.small,
        chin: r.chin,
        vline: r.vline,
        width: r.width,
        eyes: unit(a),
      ),
      _ => r,
    };
  }
  return r;
}

/// 국소 휘기 하나 (픽셀 좌표). 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다 (역방향 사상).
/// 키우기·줄이기는 Gustafsson, "Interactive Image Warping" (1993) 4.4.2 식 그대로.
/// 옮기기는 4.4.1 식 대신 부드러운 종 모양을 쓴다 — 4.4.1 은 옮기는 양이 반경보다 아주 작으면(얼굴형이 그렇다)
/// 원 가장자리 얇은 띠에서 한꺼번에 변해 그림이 접힌다 (실제 사진으로 재 봄: 하나만 걸어도 접힘, ADR 0018).
/// 세기·자리는 GPUPixel `face_reshape_filter.cc`·CainCamera `fragment_face_reshape.glsl` (둘 다 Apache-2.0) 수치를
/// 참고했다 (코드는 옮기지 않음): 옮기는 양 얼굴 폭의 2~5%, 반경 0.25~0.35 폭.
sealed class LocalWarp {
  const new();

  /// 결과 픽셀 [x] 가 가져올 원본 위치.
  Offset source(Offset x);
}

/// GLSL smoothstep 과 같은 식.
double smoothStep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

/// 얼굴 축 (가로 = 두 눈 방향, 아래 = 턱 쪽). 픽셀 좌표.
@immutable
class FaceFrame {
  const new(this.c, this.ax, this.down);

  final Offset c;
  final Offset ax;
  final Offset down;

  double x(Offset p) => (p - c).dx * ax.dx + (p - c).dy * ax.dy;
  double y(Offset p) => (p - c).dx * down.dx + (p - c).dy * down.dy;
}

/// 얼굴 윤곽(타원으로 맞춤) 밖에서 옮기기를 줄인다 — 배경·머리카락이 끌려오지 않게 (배경 잠금).
/// 윤곽 안 1, 윤곽에서 [margin](타원 반지름 비율)만큼 밖에서 0.
@immutable
class OvalMask {
  const new(this.frame, this.a, this.b, this.margin);

  /// 중심은 [frame] 의 c (윤곽 상자 가운데).
  final FaceFrame frame;
  final double a;
  final double b;
  final double margin;

  double weight(Offset p) {
    final lx = frame.x(p) / a;
    final ly = frame.y(p) / b;
    final e = math.sqrt(lx * lx + ly * ly);
    return 1 - smoothStep(1, 1 + margin, e);
  }
}

/// 중심 [c] 둘레를 [d] 만큼 옮긴다 (반경 [r] 안만). u = x − (1 − |x−c|²/r²)² · m(x) · d.
/// 기울기 최댓값이 |d|·8/(3√3·r) 라서 |d| < 0.65·r 이면 접히지 않는다 → [maxMoveRatio] 로 막는다.
/// [mask] 가 있으면 윤곽 밖에서 줄어든다 (m).
final class TranslateWarp extends LocalWarp {
  const new(this.c, this.d, this.r, {this.mask});

  final Offset c;
  final Offset d;
  final double r;
  final OvalMask? mask;

  @override
  Offset source(Offset x) {
    final q = (x - c).distanceSquared / (r * r);
    if (q >= 1) return x;
    var w = (1 - q) * (1 - q);
    if (mask case final m?) w *= m.weight(x);
    return x - d * w;
  }
}

/// 턱 길이: 아랫입술 아래부터 턱 끝까지만 세로(얼굴 아래 방향)로 늘이거나 줄인다. 입술 위는 0 이라 입이 안 움직인다.
/// 가로는 턱 가운데 [x0] 안 1 → [x1] 밖 0, 턱 아래는 [tail0]~[tail1] 에서 다시 0 (목이 통째로 밀리지 않게).
final class ChinWarp extends LocalWarp {
  const new(
    this.frame, {
    required this.lipY,
    required this.chinY,
    required this.d,
    required this.x0,
    required this.x1,
    required this.tail0,
    required this.tail1,
  });

  final FaceFrame frame;
  final double lipY;
  final double chinY;

  /// 아래쪽 + (픽셀).
  final double d;
  final double x0;
  final double x1;
  final double tail0;
  final double tail1;

  @override
  Offset source(Offset x) {
    final lx = frame.x(x).abs();
    final ly = frame.y(x);
    final w =
        smoothStep(lipY, chinY, ly) *
        (1 - smoothStep(tail0, tail1, ly)) *
        (1 - smoothStep(x0, x1, lx));
    if (w == 0) return x;
    return x - frame.down * (d * w);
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
const maxTranslateWarps = 12;
const maxScaleWarps = 3;

/// 옮기는 양 상한 (반경 대비). 0.65 를 넘으면 접힌다 — 여유를 두고 0.5.
const maxMoveRatio = 0.5;

/// 키우기·줄이기 세기 상한. |a| < 1 이면 접히지 않는다 (g'(ρ) ≥ 1 − |a|).
const maxScaleAmount = 0.9;

/// 윤곽 밖 감쇠 폭 (얼굴 폭 대비). 좁으면 배경이 덜 끌리지만 기울기가 커진다 — 0.1 폭.
const ovalMaskMargin = 0.1;

/// 한 얼굴의 휘기 묶음. 그리는 순서 = 옮기기 → 턱 → 키우기·줄이기.
@immutable
class FaceWarps {
  const new({this.moves = const [], this.chin, this.scales = const []});

  static const none = FaceWarps();

  final List<TranslateWarp> moves;
  final ChinWarp? chin;
  final List<ScaleWarp> scales;

  bool get isEmpty => moves.isEmpty && chin == null && scales.isEmpty;

  /// 옮기기들이 같이 쓰는 윤곽 감쇠 (셰이더는 하나만 받는다).
  OvalMask? get mask => moves.isEmpty ? null : moves.first.mask;

  /// 그릴 순서대로.
  List<LocalWarp> get ordered => [...moves, ?chin, ...scales];
}

/// 얼굴 하나 + 값 → 휘기들 (픽셀 좌표, [size] = 그릴 그림 크기).
///
/// 점은 ML Kit 순서에 기대지 않고 얼굴 중심에서 본 각도로 고른다 (아래쪽 0° = 턱 끝).
/// 세기는 얼굴 폭 비율 — 큰 얼굴·작은 얼굴, 미리보기·원본 크기와 상관없이 같은 모양이 된다.
FaceWarps faceWarps(FaceGeometry face, Reshape v, Size size) {
  if (!face.usable || v == noReshape) return FaceWarps.none;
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
  final f = FaceFrame(c, ax, down);

  var minX = double.infinity;
  var maxX = -double.infinity;
  var minY = double.infinity;
  var maxY = -double.infinity;
  for (final p in oval) {
    minX = math.min(minX, f.x(p));
    maxX = math.max(maxX, f.x(p));
    minY = math.min(minY, f.y(p));
    maxY = math.max(maxY, f.y(p));
  }
  final w = maxX - minX;
  final h = maxY - minY;
  if (w <= 0 || h <= 0) return FaceWarps.none;

  // 얼굴 축으로 본 각도(아래 = 0°, 가로 + 쪽 = +)의 테두리 자리. 양옆 두 점을 각도 비율로 잇는다
  // (윤곽 점은 10° 남짓 간격 — 가장 가까운 점 하나만 고르면 고개 기울기에 따라 고르는 점이 바뀐다).
  final angles = [for (final p in oval) math.atan2(f.x(p), f.y(p))];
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

  // 윤곽 감쇠: 윤곽 상자 가운데를 중심으로 한 타원.
  final boxC = c + ax * ((minX + maxX) / 2) + down * ((minY + maxY) / 2);
  final mask = OvalMask(FaceFrame(boxC, ax, down), w / 2, h / 2, ovalMaskMargin * w / (w / 2));

  final moves = <TranslateWarp>[];
  void move(Offset p, Offset d, double r) {
    if (d == Offset.zero || moves.length >= maxTranslateWarps) return;
    final cap = r * maxMoveRatio;
    moves.add(TranslateWarp(p, d.distance > cap ? d * (cap / d.distance) : d, r, mask: mask));
  }

  // 점 p 쪽에서 얼굴 가운데로 가는 가로 방향 (가로 성분만 — 위아래로 당기면 머리카락이 비틀린다).
  Offset inward(Offset p) => f.x(p) >= 0 ? -ax : ax;

  // 갸름하게: 볼선 세 점(±75·58·40°)을 가로로만 안쪽으로. 최대 얼굴 폭 3.5%.
  if (v.slim > 0) {
    for (final (deg, k) in [(75.0, 0.8), (58.0, 1.0), (40.0, 0.8)]) {
      for (final s in [1.0, -1.0]) {
        final p = at(deg * s);
        move(p, inward(p) * (w * 0.035 * k * v.slim), w * 0.32);
      }
    }
  }
  // V라인: 턱 옆(±30·18°)을 입 아래 턱 가운데 쪽으로. 최대 3%.
  if (v.vline > 0) {
    final target = c + down * (maxY - 0.1 * w);
    for (final deg in [30.0, 18.0]) {
      for (final s in [1.0, -1.0]) {
        final p = at(deg * s);
        final dir = target - p;
        if (dir.distance == 0) continue;
        move(p, dir / dir.distance * (w * 0.03 * v.vline), w * 0.25);
      }
    }
  }
  // 얼굴 폭: 광대 높이(±85°)를 가로로 안(−)·밖(+). 최대 3%.
  if (v.width != 0) {
    for (final s in [1.0, -1.0]) {
      final p = at(85 * s);
      move(p, -inward(p) * (w * 0.03 * v.width), w * 0.35);
    }
  }
  // 턱 길이: 아랫입술 아래 ~ 턱 끝만 세로로. 최대 5%.
  ChinWarp? chin;
  if (v.chin != 0) {
    final chinY = f.y(at(0));
    var lipY = chinY - 0.2 * h;
    if (face.mouth.isNotEmpty) {
      lipY = -double.infinity;
      for (final q in face.mouth) {
        lipY = math.max(lipY, f.y(px(q)));
      }
      lipY = math.min(lipY, chinY - 0.05 * h);
    }
    chin = ChinWarp(
      f,
      lipY: lipY,
      chinY: chinY,
      d: w * 0.05 * v.chin,
      x0: 0.2 * w,
      x1: 0.35 * w,
      tail0: chinY + 0.1 * w,
      tail1: chinY + 0.35 * w,
    );
  }
  final scales = <ScaleWarp>[];
  // 얼굴 작게: 얼굴 가운데로 조금 (가운데 쪽 최대 12%, 바깥으로 갈수록 0).
  if (v.small > 0) {
    scales.add(
      ScaleWarp(c, (-0.12 * v.small).clamp(-maxScaleAmount, maxScaleAmount), math.max(w, h) * 0.75),
    );
  }
  // 눈 크게: 눈마다 키운다. 반경 = 눈 폭 × 0.8 (두 눈 사이의 절반을 넘지 않게), 가운데 최대 1.33배.
  if (v.eyes > 0) {
    final ipd = (eyeR - eyeL).distance;
    for (final eye in [face.leftEye, face.rightEye]) {
      final center = px(FaceGeometry._mean(eye));
      var e0 = double.infinity;
      var e1 = -double.infinity;
      for (final q in eye) {
        e0 = math.min(e0, f.x(px(q)));
        e1 = math.max(e1, f.x(px(q)));
      }
      final r = math.max(math.min((e1 - e0) * 0.8, ipd * 0.5), 1).toDouble();
      if (scales.length < maxScaleWarps) {
        scales.add(ScaleWarp(center, (0.25 * v.eyes).clamp(-maxScaleAmount, maxScaleAmount), r));
      }
    }
  }
  return FaceWarps(moves: moves, chin: chin, scales: scales);
}

/// 그릴 순서대로 (옮기기 → 턱 → 키우기·줄이기).
List<LocalWarp> orderedWarps(FaceWarps w) => w.ordered;
