import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Color, Offset, Rect, Size;

import 'package:beautychange/features/editor/live/face_patch.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals, mapEquals;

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
    this.red,
    this.mesh,
    this.patch,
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

  /// 이 사람 피부색보다 붉은 자리 (붉은기 줄이기, live_red.dart redMapIn). 없으면 null → 도구 숨김.
  final RedMap? red;

  /// 얼굴 표면 점 478개의 (x, y, z) — 카메라 효과(ADR 0062)가 쓴다. x·y 는 0~1, z 는 그림 너비가 1 (작을수록 카메라 쪽).
  /// 사진 편집(ML Kit)에는 없다.
  final Float32List? mesh;

  /// 그 얼굴 둘레의 밝기·살 지도 (카메라 효과가 머리카락·손 위에 뜨지 않게).
  final FacePatch? patch;

  FaceGeometry withLipsCovered(bool covered) => withMarks(lipsCovered: covered);

  /// 사진 색으로 잰 표시를 붙인 것 (얼굴을 찾을 때 한 번, FaceStore).
  FaceGeometry withMarks({
    bool? lipsCovered,
    TeethMask? teeth,
    List<Blemish>? blemishes,
    RedMap? red,
  }) => FaceGeometry(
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
    red: red ?? this.red,
    mesh: mesh,
    patch: patch,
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
      listEquals(other.blemishes, blemishes) &&
      other.red == red;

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
    red,
  );

  static bool _listEq(List<Offset> a, List<Offset> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// 얼굴 속 붉은 자리: [box](원본 0~1)를 [cols]×[rows] 칸으로 나눈 진하기(0~255)와 그 사람 피부색 [tone].
@immutable
class RedMap {
  const new(this.box, this.cols, this.rows, this.alpha, this.tone);

  final Rect box;
  final int cols;
  final int rows;
  final Uint8List alpha;
  final Color tone;

  @override
  bool operator ==(Object other) =>
      other is RedMap &&
      other.box == box &&
      other.cols == cols &&
      other.rows == rows &&
      other.tone == tone &&
      listEquals(other.alpha, alpha);

  @override
  int get hashCode => Object.hash(box, cols, rows, tone, Object.hashAll(alpha));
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

/// 얼굴형 값 (계획에서 읽음): 도구 id → 세기. 한쪽 막대는 0~1, 양쪽 막대는 -1~1. 0 인 도구는 담지 않는다.
@immutable
class Reshape {
  const new([this.by = const {}]);

  final Map<String, double> by;

  double operator [](String toolId) => by[toolId] ?? 0;

  @override
  bool operator ==(Object other) => other is Reshape && mapEquals(other.by, by);

  @override
  int get hashCode =>
      Object.hashAllUnordered([for (final e in by.entries) Object.hash(e.key, e.value)]);

  @override
  String toString() => 'Reshape($by)';
}

const Reshape noReshape = Reshape();

/// 실시간 렌더러가 그리는 얼굴형 도구 (화면 순서는 tools.yaml).
const reshapeTools = {
  'face.shape.slim',
  'face.shape.small',
  'face.chin.length',
  'face.jaw.vline',
  'face.width',
  'face.midface.length',
  'face.cheekbone',
  'face.forehead.height',
  'face.eyes.size',
  'face.eyes.height',
  'face.eyes.distance',
  'face.eyes.tilt',
  'face.nose.size',
  'face.nose.wing',
  'face.nose.bridge',
  'face.nose.tip',
  'face.philtrum',
  'face.mouth.size',
  'face.lips.thickness',
  'face.mouth.smile',
  'face.brows.height',
  'face.brows.tilt',
  'face.brows.thickness',
};

/// 계획에서 얼굴형 값. [face] 면 그 얼굴에 보이는 값 (모두 + 그 얼굴에만 건 것, ADR 0037).
Reshape reshapeOf(RenderPlan plan, {int? face}) {
  final by = <String, double>{};
  for (final s in plan.stepsFor(face)) {
    if (!reshapeTools.contains(s.tool.id)) continue;
    final max = s.tool.params.firstWhere((p) => p.name == 'amount').max ?? 100;
    final v = (((s.params['amount'] as num?) ?? 0) / max).clamp(-1.0, 1.0);
    // 나중에 건 0 은 앞의 값을 지운다.
    if (v == 0) {
      by.remove(s.tool.id);
    } else {
      by[s.tool.id] = v;
    }
  }
  return by.isEmpty ? noReshape : Reshape(by);
}

/// 국소 휘기 하나 (픽셀 좌표). 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다 (역방향 사상).
/// 키우기·줄이기는 Gustafsson, "Interactive Image Warping" (1993) 4.4.2 식 그대로.
/// 옮기기는 4.4.1 식 대신 부드러운 종 모양을 쓴다 — 4.4.1 은 옮기는 양이 반경보다 아주 작으면(얼굴형이 그렇다)
/// 원 가장자리 얇은 띠에서 한꺼번에 변해 그림이 접힌다 (실제 사진으로 재 봄: 하나만 걸어도 접힘, ADR 0018).
/// 세기·자리는 GPUPixel `face_reshape_filter.cc`·CainCamera `fragment_face_reshape.glsl` (둘 다 Apache-2.0) 수치를
/// 참고했다 (코드는 옮기지 않음): 옮기는 양 얼굴 폭의 2~5%, 반경 0.25~0.35 폭.
abstract class LocalWarp {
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

/// 세로 띠: [from] 위는 0, [to] 부터는 [d] 만큼 통째로, [tail0]~[tail1] 에서 다시 0 (목·머리가 통째로 밀리지 않게).
/// 사이가 늘어나거나 줄어든다 — 턱 길이(아랫입술~턱 끝)·중안부(눈 밑~코 밑)·인중(코 밑~윗입술)·이마(눈썹~이마 끝)가 같은 식이다.
/// 가로는 얼굴 가운데 [x0] 안 1 → [x1] 밖 0. 위로 가는 띠(이마)는 [frame] 의 아래 축을 뒤집어 쓴다.
final class BandWarp extends LocalWarp {
  const new(
    this.frame, {
    required this.from,
    required this.to,
    required this.d,
    required this.x0,
    required this.x1,
    required this.tail0,
    required this.tail1,
  });

  final FaceFrame frame;
  final double from;
  final double to;

  /// 축 방향 + (픽셀).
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
        smoothStep(from, to, ly) *
        (1 - smoothStep(tail0, tail1, ly)) *
        (1 - smoothStep(x0, x1, lx));
    if (w == 0) return x;
    return x - frame.down * (d * w);
  }
}

/// 얼굴 부위 하나 (타원 자리): 옮기기 [d] + 가로·세로 늘이기 [sx]·[sy] + 돌리기 [turn] 을 한 식으로.
/// u = x − w·(d + A·v), A = [[sx, −turn], [turn, sy]], w = (1 − q)², q = 타원으로 잰 거리² — 타원 밖은 그대로.
/// 코·입·눈·눈썹이 전부 이 부품에 값만 다르게 넣은 것이다.
/// 가운데 배율 = 1/(1 − s). |s| ≤ [maxPatchStretch] 면 접히지 않는다 (줄이는 쪽 한계 1.25, 키우는 쪽 1).
final class PatchWarp extends LocalWarp {
  const new(
    this.frame, {
    required this.rx,
    required this.ry,
    this.d = Offset.zero,
    this.sx = 0,
    this.sy = 0,
    this.turn = 0,
  });

  /// c = 자리 가운데, ax·down = 얼굴 축.
  final FaceFrame frame;
  final double rx;
  final double ry;

  /// 얼굴 축으로 (가로, 아래) 픽셀.
  final Offset d;
  final double sx;
  final double sy;

  /// 라디안 (작은 각).
  final double turn;

  @override
  Offset source(Offset x) {
    if (rx <= 0 || ry <= 0) return x;
    final lx = frame.x(x);
    final ly = frame.y(x);
    final q = (lx * lx) / (rx * rx) + (ly * ly) / (ry * ry);
    if (q >= 1) return x;
    final w = (1 - q) * (1 - q);
    return x -
        frame.ax * (w * (d.dx + sx * lx - turn * ly)) -
        frame.down * (w * (d.dy + turn * lx + sy * ly));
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
const maxTranslateWarps = 16;
const maxScaleWarps = 3;
const maxBandWarps = 4;
const maxPatchWarps = 14;

/// 부위를 늘이고 줄이는 세기 상한.
const maxPatchStretch = 0.6;

/// 옮기는 양 상한 (반경 대비). 0.65 를 넘으면 접힌다 — 여유를 두고 0.5.
const maxMoveRatio = 0.5;

/// 키우기·줄이기 세기 상한. |a| < 1 이면 접히지 않는다 (g'(ρ) ≥ 1 − |a|).
const maxScaleAmount = 0.9;

/// 윤곽 밖 감쇠 폭 (얼굴 폭 대비). 좁으면 배경이 덜 끌리지만 기울기가 커진다 — 0.1 폭.
const ovalMaskMargin = 0.1;

/// 한 얼굴의 휘기 묶음. 그리는 순서 = 부위 → 옮기기 → 세로 띠 → 키우기·줄이기.
/// 부위가 먼저다: 부위 자리는 원래 얼굴 점에서 재므로 얼굴이 아직 안 움직였을 때 걸어야 제자리다.
@immutable
class FaceWarps {
  const new({
    this.patches = const [],
    this.moves = const [],
    this.bands = const [],
    this.scales = const [],
  });

  static const none = FaceWarps();

  final List<PatchWarp> patches;
  final List<TranslateWarp> moves;
  final List<BandWarp> bands;
  final List<ScaleWarp> scales;

  bool get isEmpty => patches.isEmpty && moves.isEmpty && bands.isEmpty && scales.isEmpty;

  /// 옮기기들이 같이 쓰는 윤곽 감쇠 (셰이더는 하나만 받는다).
  OvalMask? get mask => moves.isEmpty ? null : moves.first.mask;

  /// 그릴 순서대로.
  List<LocalWarp> get ordered => [...patches, ...moves, ...bands, ...scales];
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
  final slim = v['face.shape.slim'];
  if (slim > 0) {
    for (final (deg, k) in [(75.0, 0.8), (58.0, 1.0), (40.0, 0.8)]) {
      for (final s in [1.0, -1.0]) {
        final p = at(deg * s);
        move(p, inward(p) * (w * 0.035 * k * slim), w * 0.32);
      }
    }
  }
  // V라인: 턱 옆(±30·18°)을 입 아래 턱 가운데 쪽으로. 최대 3%.
  final vline = v['face.jaw.vline'];
  if (vline > 0) {
    final target = c + down * (maxY - 0.1 * w);
    for (final deg in [30.0, 18.0]) {
      for (final s in [1.0, -1.0]) {
        final p = at(deg * s);
        final dir = target - p;
        if (dir.distance == 0) continue;
        move(p, dir / dir.distance * (w * 0.03 * vline), w * 0.25);
      }
    }
  }
  // 얼굴 폭: 광대 높이(±85°)를 가로로 안(−)·밖(+). 최대 3%.
  final width = v['face.width'];
  if (width != 0) {
    for (final s in [1.0, -1.0]) {
      final p = at(85 * s);
      move(p, -inward(p) * (w * 0.03 * width), w * 0.35);
    }
  }

  final m = _Marks.of(face, px, f, w: w, h: h, chinY: f.y(at(0)), topY: f.y(at(180)));

  // 광대: 눈 밑 높이의 옆선만 안(−)·밖(+). 최대 2.5%, 얼굴 폭보다 좁은 자리.
  final cheekbone = v['face.cheekbone'];
  if (cheekbone != 0) {
    for (final side in [1.0, -1.0]) {
      final deg = math.atan2((side > 0 ? maxX : minX), m.eyeBottom + 0.05 * w) * 180 / math.pi;
      final p = at(deg);
      move(p, -inward(p) * (w * 0.025 * cheekbone), w * 0.24);
    }
  }

  final patches = <PatchWarp>[];
  // 부위 하나: 가운데(얼굴 축 px)와 타원, 값들. 옮기는 양·늘이기는 접히지 않는 한도로 자른다.
  void patch(
    Offset at, {
    required double rx,
    required double ry,
    Offset d = Offset.zero,
    double sx = 0,
    double sy = 0,
    double turn = 0,
  }) {
    if (rx <= 0 || ry <= 0 || patches.length >= maxPatchWarps) return;
    if (d == Offset.zero && sx == 0 && sy == 0 && turn == 0) return;
    double cap(double x, double limit) => x.clamp(-limit, limit);
    patches.add(
      PatchWarp(
        FaceFrame(c + ax * at.dx + down * at.dy, ax, down),
        rx: rx,
        ry: ry,
        d: Offset(cap(d.dx, rx * maxMoveRatio), cap(d.dy, ry * maxMoveRatio)),
        sx: cap(sx, maxPatchStretch),
        sy: cap(sy, maxPatchStretch),
        turn: turn,
      ),
    );
  }

  // 코: 눈 사이 ~ 코 밑 길이(noseLen) 기준 자리. 입술·눈까지 안 닿는 타원.
  final nose = m.noseLen;
  Offset onNose(double t) => Offset.lerp(m.eyesMid, m.noseBase, t)!;
  patch(
    onNose(0.72),
    rx: 0.24 * w,
    ry: 0.6 * nose,
    sx: 0.3 * v['face.nose.size'],
    sy: 0.18 * v['face.nose.size'],
  );
  patch(onNose(0.86), rx: 0.22 * w, ry: 0.36 * nose, sx: 0.34 * v['face.nose.wing']);
  patch(onNose(0.45), rx: 0.13 * w, ry: 0.5 * nose, sx: 0.45 * v['face.nose.bridge']);
  patch(onNose(0.9), rx: 0.2 * w, ry: 0.42 * nose, d: Offset(0, 0.024 * w * v['face.nose.tip']));

  // 입: 크기·두께는 입 자리에서 늘이기, 미소는 양 끝만 위·바깥으로.
  final mouthW = m.mouthRight.dx - m.mouthLeft.dx;
  final mouthC = Offset((m.mouthLeft.dx + m.mouthRight.dx) / 2, (m.lipTop + m.lipBottom) / 2);
  final mouthS = 0.28 * v['face.mouth.size'];
  patch(
    mouthC,
    rx: 0.95 * mouthW,
    ry: math.min(0.62 * mouthW, math.max(mouthC.dy - m.noseBase.dy, 0.3 * mouthW)),
    sx: mouthS,
    sy: mouthS,
  );
  patch(
    mouthC,
    rx: 0.75 * mouthW,
    ry: 1.15 * (m.lipBottom - m.lipTop),
    sy: 0.33 * v['face.lips.thickness'],
  );
  final smile = v['face.mouth.smile'];
  for (final (corner, side) in [(m.mouthLeft, -1.0), (m.mouthRight, 1.0)]) {
    patch(
      corner,
      rx: 0.48 * mouthW,
      ry: 0.4 * mouthW,
      d: Offset(side * 0.016 * w * smile, -0.027 * w * smile),
    );
  }

  // 눈: 사이(바깥으로 +)·눈꼬리(올리기 +)·세로 크기를 눈마다 한 자리에서.
  final apart = 0.03 * w * v['face.eyes.distance'];
  for (final e in m.eyes) {
    patch(
      e.at,
      rx: 0.95 * e.width,
      ry: 0.75 * e.width,
      d: Offset(e.side * apart, 0),
      sy: 0.32 * v['face.eyes.height'],
      turn: -e.side * 0.17 * v['face.eyes.tilt'],
    );
  }

  // 눈썹: 높이(올리기 +)·각도(꼬리 올리기 +)는 넓은 자리, 두께는 눈썹에 붙은 좁은 자리.
  for (final b in m.brows) {
    patch(
      b.at,
      rx: 0.8 * b.width,
      ry: math.min(0.13 * w, 0.8 * b.toEye),
      d: Offset(0, -0.03 * w * v['face.brows.height']),
      turn: -b.side * 0.15 * v['face.brows.tilt'],
    );
    patch(
      b.at,
      rx: 0.7 * b.width,
      ry: math.min(math.max(1.8 * b.height, 0.05 * w), 0.6 * b.toEye),
      sy: 0.45 * v['face.brows.thickness'],
    );
  }

  final bands = <BandWarp>[];
  // 세로 띠: 늘이는 사이(from~to)가 접히지 않게 옮기는 양을 그 길이의 45% 로 막는다 (smoothstep 기울기 최대 1.5).
  // 띠 자리는 결과 그림 기준이라, 끝점이 [d] 만큼 제대로 옮겨 가려면 위로 옮길 때 끝을 그만큼 당겨 둔다.
  double fit(double d, double from, double to) {
    final cap = 0.45 * (to - from);
    return d.clamp(-cap, cap);
  }

  // 인중: 코 밑~윗입술 사이. 입만 움직이고 턱은 그대로 — 가로 가운데는 입이다 (고개를 돌린 얼굴은 입이 얼굴
  // 가운데에 없어, 얼굴 가운데로 재면 턱선이 같이 끌려 꺾인다. 그림으로 확인).
  final philtrum = v['face.philtrum'];
  if (philtrum != 0 && m.lipTop - m.noseBase.dy > 1) {
    final d = fit(0.034 * w * philtrum, m.noseBase.dy, m.lipTop);
    bands.add(
      BandWarp(
        FaceFrame(c + ax * mouthC.dx, ax, down),
        from: m.noseBase.dy,
        to: m.lipTop + math.min(d, 0),
        d: d,
        x0: 0.55 * mouthW,
        x1: 0.95 * mouthW,
        tail0: m.lipBottom + math.max(d, 0),
        tail1: m.lipBottom + 0.8 * (m.chinY - m.lipBottom),
      ),
    );
  }
  // 중안부: 눈 밑~코 밑 사이를 줄이고(−) 늘린다(+). 코 밑·입·턱은 모양 그대로 같이 오르내린다.
  var lower = 0.0;
  final midface = v['face.midface.length'];
  if (midface != 0) {
    final from = m.eyeBottom + 0.02 * w;
    lower = fit(0.055 * w * midface, from, m.noseBase.dy);
    bands.add(
      BandWarp(
        f,
        from: from,
        to: m.noseBase.dy + math.min(lower, 0),
        d: lower,
        x0: 0.5 * w,
        x1: 0.75 * w,
        tail0: m.chinY + 0.1 * w,
        tail1: m.chinY + 0.45 * w,
      ),
    );
  }
  // 턱 길이: 아랫입술 아래 ~ 턱 끝만 세로로. 최대 5%. 중안부가 얼굴 아래를 옮겼으면 그만큼 따라간다.
  final chin = v['face.chin.length'];
  if (chin != 0) {
    final chinY = m.chinY + lower;
    bands.add(
      BandWarp(
        f,
        from: math.min(m.lipBottom + lower, chinY - 0.05 * h),
        to: chinY,
        d: w * 0.05 * chin,
        x0: 0.2 * w,
        x1: 0.35 * w,
        tail0: chinY + 0.1 * w,
        tail1: chinY + 0.35 * w,
      ),
    );
  }
  // 이마: 눈썹 위 ~ 이마 끝을 위로 늘리고(+) 줄인다(−). 아래 축을 뒤집은 띠.
  final forehead = v['face.forehead.height'];
  if (forehead != 0) {
    final from = -m.browTop + 0.02 * w;
    final to = -m.topY;
    if (to - from > 1) {
      final d = fit(0.05 * w * forehead, from, to);
      bands.add(
        BandWarp(
          FaceFrame(c, ax, -down),
          from: from,
          to: to + math.min(d, 0),
          d: d,
          x0: 0.35 * w,
          x1: 0.62 * w,
          tail0: to + 0.08 * w,
          tail1: to + 0.4 * w,
        ),
      );
    }
  }

  final scales = <ScaleWarp>[];
  // 얼굴 작게: 얼굴 가운데로 조금 (가운데 쪽 최대 12%, 바깥으로 갈수록 0).
  final small = v['face.shape.small'];
  if (small > 0) {
    scales.add(
      ScaleWarp(c, (-0.12 * small).clamp(-maxScaleAmount, maxScaleAmount), math.max(w, h) * 0.75),
    );
  }
  // 눈 크게: 눈마다 키운다. 반경 = 눈 폭 × 0.8 (두 눈 사이의 절반을 넘지 않게), 가운데 최대 1.33배.
  final eyes = v['face.eyes.size'];
  if (eyes > 0) {
    final ipd = (eyeR - eyeL).distance;
    for (final e in m.eyes) {
      scales.add(
        ScaleWarp(
          // 눈 사이를 벌렸으면 옮겨 간 자리에서 키운다.
          c + ax * (e.at.dx + e.side * apart) + down * e.at.dy,
          (0.25 * eyes).clamp(-maxScaleAmount, maxScaleAmount),
          math.max(math.min(e.width * 0.8, ipd * 0.5), 1).toDouble(),
        ),
      );
    }
  }
  return FaceWarps(patches: patches, moves: moves, bands: bands, scales: scales);
}

/// 부위 자리 (얼굴 축 px: dx = 가로, dy = 아래). 윤곽이 없는 부위는 얼굴 비율로 짐작한다.
typedef _Eye = ({Offset at, double width, double side});
typedef _Brow = ({Offset at, double width, double height, double side, double toEye});

class _Marks {
  new({
    required this.eyes,
    required this.eyesMid,
    required this.eyeBottom,
    required this.brows,
    required this.browTop,
    required this.noseBase,
    required this.mouthLeft,
    required this.mouthRight,
    required this.lipTop,
    required this.lipBottom,
    required this.chinY,
    required this.topY,
  });

  factory of(
    FaceGeometry face,
    Offset Function(Offset) px,
    FaceFrame f, {
    required double w,
    required double h,
    required double chinY,
    required double topY,
  }) {
    List<Offset> local(List<Offset> ps) => [
      for (final p in ps)
        if (px(p) case final q) Offset(f.x(q), f.y(q)),
    ];
    Rect box(List<Offset> ps) {
      var r = Rect.fromLTRB(ps.first.dx, ps.first.dy, ps.first.dx, ps.first.dy);
      for (final p in ps.skip(1)) {
        r = Rect.fromLTRB(
          math.min(r.left, p.dx),
          math.min(r.top, p.dy),
          math.max(r.right, p.dx),
          math.max(r.bottom, p.dy),
        );
      }
      return r;
    }

    final eyePts = [local(face.leftEye), local(face.rightEye)];
    final eyeMeans = [for (final e in eyePts) FaceGeometry._mean(e)];
    final eyesMid = (eyeMeans[0] + eyeMeans[1]) / 2;
    double sideOf(Offset p) => p.dx >= eyesMid.dx ? 1 : -1;
    final eyes = <_Eye>[
      for (final (i, e) in eyePts.indexed)
        (at: eyeMeans[i], width: box(e).width, side: sideOf(eyeMeans[i])),
    ];
    final eyeBottom = math.max(box(eyePts[0]).bottom, box(eyePts[1]).bottom);

    // 눈썹: 위·아래 선. 없으면 눈 위 얼굴 폭 0.16 자리에 눈보다 조금 넓게.
    _Brow brow(int i, List<Offset> line) {
      if (line.length < 2) {
        return (
          at: eyes[i].at - Offset(0, 0.16 * w),
          width: 1.3 * eyes[i].width,
          height: 0.04 * w,
          side: eyes[i].side,
          toEye: 0.16 * w,
        );
      }
      final r = box(local(line));
      // 눈·눈썹의 왼쪽·오른쪽 이름을 믿지 않는다 — 가까운 눈이 제 눈이다.
      final eye = eyes.reduce(
        (a, b) => (b.at - r.center).distance < (a.at - r.center).distance ? b : a,
      );
      return (
        at: r.center,
        width: math.max(r.width, eye.width),
        height: r.height,
        side: eye.side,
        toEye: math.max(eye.at.dy - r.center.dy, 0.08 * w),
      );
    }

    final brows = [
      brow(0, [...face.leftBrow, ...face.leftBrowBottom]),
      brow(1, [...face.rightBrow, ...face.rightBrowBottom]),
    ];
    final browTop = math.min(
      eyesMid.dy - 0.12 * w,
      [for (final b in brows) b.at.dy - b.height / 2].fold(double.infinity, math.min),
    );

    // 아래쪽: 눈~턱을 나눈 비율로 짐작한 뒤 윤곽이 있으면 그걸 쓴다.
    final low = chinY - eyesMid.dy;
    final noseBase = face.noseBottom.isNotEmpty
        ? FaceGeometry._mean(local(face.noseBottom))
        : Offset(eyesMid.dx, eyesMid.dy + 0.42 * low);
    final lips = local([...face.upperLip, ...face.mouth]);
    final hasLips = face.upperLip.isNotEmpty && face.mouth.length >= 2;
    final lipBox = hasLips ? box(lips) : null;
    // 아랫입술 선만 있어도 턱 길이는 그 아래만 움직인다.
    var lipBottom = face.mouth.isNotEmpty ? box(local(face.mouth)).bottom : chinY - 0.2 * h;
    lipBottom = math.min(lipBottom, chinY - 0.05 * h);
    final lipTop = math.min(lipBox?.top ?? lipBottom - 0.1 * low, lipBottom - 0.02 * w);
    final half = (lipBox?.width ?? 0.36 * w) / 2;
    final mx = lipBox?.center.dx ?? noseBase.dx;
    // 입꼬리 높이 = 가장 왼쪽·오른쪽 입술 점들의 가운데 (비스듬한 입도 제자리).
    double cornerY(double side) {
      if (lipBox == null) return (lipTop + lipBottom) / 2;
      final edge = side < 0 ? lipBox.left : lipBox.right;
      return FaceGeometry._mean([
        for (final p in lips)
          if ((p.dx - edge).abs() <= 0.06 * lipBox.width) p,
      ]).dy;
    }

    return _Marks(
      eyes: eyes,
      eyesMid: eyesMid,
      eyeBottom: eyeBottom,
      brows: brows,
      browTop: browTop,
      noseBase: noseBase,
      mouthLeft: Offset(mx - half, cornerY(-1)),
      mouthRight: Offset(mx + half, cornerY(1)),
      lipTop: lipTop,
      lipBottom: lipBottom,
      chinY: chinY,
      topY: topY,
    );
  }

  final List<_Eye> eyes;
  final Offset eyesMid;
  final double eyeBottom;
  final List<_Brow> brows;
  final double browTop;
  final Offset noseBase;
  final Offset mouthLeft;
  final Offset mouthRight;
  final double lipTop;
  final double lipBottom;
  final double chinY;
  final double topY;

  double get noseLen => math.max(noseBase.dy - eyesMid.dy, 1);
}

/// 그릴 순서대로 (부위 → 옮기기 → 세로 띠 → 키우기·줄이기).
List<LocalWarp> orderedWarps(FaceWarps w) => w.ordered;
