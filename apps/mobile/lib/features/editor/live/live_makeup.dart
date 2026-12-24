import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;

/// 화장 단계 (ADR 0035, docs/design/RETOUCH_MAKEUP_PLAN.md). 미리보기·저장이 같은 [paintMakeup] 하나를 쓴다.
///
/// 얼굴 점(ML Kit 윤곽, 0~1)으로 부위 모양을 그려 섞는다. 계산식 근거는 docs/research/engine_makeup_2026-12-23.md 2장.
/// - 색은 "색 섞기"(BlendMode.color: 밝기는 사진 그대로, 색만 바꿈)로 결·주름·그늘을 살리고,
///   진한 색은 곱하기를 조금 더해 깊이를 준다. 덮어 칠하기(normal)는 쓰지 않는다 — 어두운 피부가 잿빛이 된다.
/// - 경계는 얼굴 폭에 비례해 흐린다 (큰 사진·작은 미리보기에서 같은 모양).
/// - 얼굴형으로 휜 사진 위에 그리므로 점도 같은 휘기로 옮긴다 ([warpForward]).
/// - 화면 단계 순서는 tools.yaml(⑤ 화장 → ⑦ 색)과 달리 필터·톤 **뒤**에 그린다. 막대를 끌 때마다 필터를
///   다시 굽지 않아도 돼서 가볍고(발열), 고른 립 색이 필터에 물들지 않고 그대로 보인다. ADR 0035.

/// 립 마감.
enum LipFinish { matte, glossy, gradient }

@immutable
class MakeupPart {
  const new(this.color, this.amount);

  final Color color;

  /// 0~1.
  final double amount;

  @override
  bool operator ==(Object other) =>
      other is MakeupPart && other.color == color && other.amount == amount;

  @override
  int get hashCode => Object.hash(color, amount);
}

@immutable
class MakeupRecipe {
  const new({
    this.lip,
    this.lipFinish = LipFinish.matte,
    this.blush,
    this.shadow,
    this.brow,
    this.lens,
  });

  static const none = MakeupRecipe();

  final MakeupPart? lip;
  final LipFinish lipFinish;
  final MakeupPart? blush;
  final MakeupPart? shadow;
  final MakeupPart? brow;
  final MakeupPart? lens;

  List<MakeupPart?> get _parts => [lip, blush, shadow, brow, lens];

  bool get isEmpty => _parts.every((p) => p == null || p.amount <= 0);

  @override
  bool operator ==(Object other) =>
      other is MakeupRecipe && other.lipFinish == lipFinish && listEquals(other._parts, _parts);

  @override
  int get hashCode => Object.hash(lipFinish, Object.hashAll(_parts));
}

/// 이 렌더러가 그리는 화장 도구.
const makeupTools = {
  'makeup.lip',
  'makeup.blush',
  'makeup.eyeshadow',
  'makeup.brow',
  'makeup.lens',
};

/// "#RRGGBB" → 색. 모르는 값이면 null (그 부위를 그리지 않는다).
Color? parseHexColor(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(v.trim());
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// 계획에서 화장 값만.
MakeupRecipe makeupOf(RenderPlan plan) {
  MakeupPart? lip;
  var finish = LipFinish.matte;
  MakeupPart? blush;
  MakeupPart? shadow;
  MakeupPart? brow;
  MakeupPart? lens;
  MakeupPart? part(Map<String, Object?> p) {
    final c = parseHexColor(p['color']);
    final a = (((p['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
    return c == null || a <= 0 ? null : MakeupPart(c, a);
  }

  for (final s in plan.steps) {
    switch (s.tool.id) {
      case 'makeup.lip':
        lip = part(s.params);
        finish = switch (s.params['finish']) {
          'glossy' => LipFinish.glossy,
          'gradient' => LipFinish.gradient,
          _ => LipFinish.matte,
        };
      case 'makeup.blush':
        blush = part(s.params);
      case 'makeup.eyeshadow':
        shadow = part(s.params);
      case 'makeup.brow':
        brow = part(s.params);
      case 'makeup.lens':
        lens = part(s.params);
    }
  }
  return MakeupRecipe(
    lip: lip,
    lipFinish: finish,
    blush: blush,
    shadow: shadow,
    brow: brow,
    lens: lens,
  );
}

/// 휘기의 앞 방향: 원본 자리 [p] 가 휜 그림 어디로 가나. 휘기는 결과 → 원본([warpSource])만 알아서
/// 고정점 반복으로 푼다 (휘기는 항등에 가까워 몇 번이면 수렴한다 — 옮김 상한 0.5 반경).
Offset warpForward(Offset p, List<LocalWarp> warps) {
  if (warps.isEmpty) return p;
  var x = p;
  for (var i = 0; i < 8; i++) {
    x += p - warpSource(x, warps);
  }
  return x;
}

/// 얼굴 하나의 부위 점을 결과 칸 픽셀로 옮기는 도구.
class _Space {
  new(this.face, this.baseW, this.baseH, this.toOut, this.warps);

  final FaceGeometry face;
  final int baseW;
  final int baseH;
  final Offset Function(double x, double y) toOut;
  final List<LocalWarp> warps;

  Offset at(Offset p) {
    final w = warpForward(Offset(p.dx * baseW, p.dy * baseH), warps);
    return toOut(w.dx / baseW, w.dy / baseH);
  }

  List<Offset> all(List<Offset> ps) => [for (final p in ps) at(p)];
}

/// 화장을 [size] 칸에 그린다 (톤·필터 다음, 효과 앞). [faces] 는 원본 바로 세운 그림 기준 0~1.
/// [toOut] 은 원본 0~1 자리 → 결과 칸 픽셀 (LiveRecipe.baseToOut). [reshape] 는 사진에 건 얼굴형.
void paintMakeup(
  Canvas canvas,
  Size size,
  MakeupRecipe m,
  List<FaceGeometry> faces, {
  required int baseW,
  required int baseH,
  required Offset Function(double x, double y) toOut,
  Reshape reshape = noReshape,
}) {
  if (m.isEmpty) return;
  canvas
    ..save()
    ..clipRect(Offset.zero & size);
  for (final face in faces) {
    if (!face.usable) continue;
    final warps = reshape == noReshape
        ? const <LocalWarp>[]
        : orderedWarps(faceWarps(face, reshape, Size(baseW.toDouble(), baseH.toDouble())));
    final s = _Space(face, baseW, baseH, toOut, warps);
    final le = s.all(face.leftEye);
    final re = s.all(face.rightEye);
    final lc = FaceGeometry.meanOf(le);
    final rc = FaceGeometry.meanOf(re);
    // 얼굴 축: u = 두 눈 방향, v = 그에 수직인 턱 쪽. 크기 단위 = 두 눈 사이 거리.
    final eyeSpan = rc - lc;
    final unit = eyeSpan.distance;
    if (unit < 2) continue;
    final u = eyeSpan / unit;
    var v = Offset(-u.dy, u.dx);
    final ovalC = FaceGeometry.meanOf(s.all(face.oval));
    if (_dot(ovalC - (lc + rc) / 2, v) < 0) v = -v;
    final g = _Geo(unit, u, v);
    if (m.blush case final p?) _blush(canvas, s, g, p, lc, rc);
    if (m.shadow case final p?) {
      _shadow(canvas, g, p, le, lc, s.all(face.leftBrowBottom), s.all(face.leftBrow), -1);
      _shadow(canvas, g, p, re, rc, s.all(face.rightBrowBottom), s.all(face.rightBrow), 1);
    }
    if (m.brow case final p?) {
      _brow(canvas, g, p, s.all(face.leftBrow), s.all(face.leftBrowBottom), le);
      _brow(canvas, g, p, s.all(face.rightBrow), s.all(face.rightBrowBottom), re);
    }
    if (m.lens case final p?) {
      _lens(canvas, g, p, le, lc);
      _lens(canvas, g, p, re, rc);
    }
    if (m.lip case final p?) _lip(canvas, s, g, p, m.lipFinish);
  }
  canvas.restore();
}

double _dot(Offset a, Offset b) => a.dx * b.dx + a.dy * b.dy;

/// 얼굴 축과 크기 (결과 칸 픽셀).
class _Geo {
  new(this.unit, this.u, this.v);

  final double unit;
  final Offset u;
  final Offset v;

  double along(Offset p) => _dot(p, u);
  double down(Offset p) => _dot(p, v);

  Paint blur(double k) =>
      Paint()..maskFilter = MaskFilter.blur(BlurStyle.normal, math.max(0.5, unit * k));
}

/// 점들을 지나는 매끈한 닫힌 길 (가운데 점끼리 2차 곡선).
Path _smoothClosed(List<Offset> ps) {
  final path = Path();
  if (ps.length < 3) return path;
  Offset mid(Offset a, Offset b) => (a + b) / 2;
  final start = mid(ps.last, ps.first);
  path.moveTo(start.dx, start.dy);
  for (var i = 0; i < ps.length; i++) {
    final c = ps[i];
    final e = mid(c, ps[(i + 1) % ps.length]);
    path.quadraticBezierTo(c.dx, c.dy, e.dx, e.dy);
  }
  return path..close();
}

/// 위 선(왼→오)·아래 선(오→왼)을 이은 닫힌 모양. 선마다 얼굴 가로축으로 줄 세운다 (ML Kit 순서에 기대지 않는다).
Path _band(_Geo g, List<Offset> top, List<Offset> bottom) {
  final t = [...top]..sort((a, b) => g.along(a).compareTo(g.along(b)));
  final b = [...bottom]..sort((a, b) => g.along(b).compareTo(g.along(a)));
  return _smoothClosed([...t, ...b]);
}

/// 색 섞기 두 겹: 색만 바꾸기(밝기 그대로) + 진한 색이면 곱하기로 깊이. [a] = 0~1 세기.
void _colorize(
  Canvas canvas,
  Path shape,
  _Geo g,
  double feather,
  Color color,
  double a, {
  double depth = 0.35,
  double hue = 1,
}) {
  // 1) 마스크 모양을 그린 층을 만든 뒤 그 안에서 색 섞기는 바탕(사진)과 해야 한다 — 층 안에서 섞으면 바탕이 없다.
  //    그래서 흐린 모양을 색으로 칠해 그 색 층 자체를 BlendMode.color 로 사진 위에 얹는다.
  final bounds = shape.getBounds().inflate(g.unit * feather * 3 + 2);
  if (hue > 0) {
    canvas
      ..saveLayer(bounds, Paint()..blendMode = BlendMode.color)
      ..drawPath(shape, g.blur(feather)..color = color.withValues(alpha: a * hue))
      ..restore();
  }
  if (depth > 0) {
    final lum = color.computeLuminance();
    // 밝은 색(코랄·누드)은 곱하기를 줄인다 — 사진을 탁하게 어둡히지 않게.
    final d = depth * (1 - lum).clamp(0.0, 1.0);
    if (d > 0.01) {
      canvas
        ..saveLayer(bounds, Paint()..blendMode = BlendMode.multiply)
        ..drawPath(shape, g.blur(feather)..color = color.withValues(alpha: a * d))
        ..restore();
    }
  }
}

void _lip(Canvas canvas, _Space s, _Geo g, MakeupPart p, LipFinish finish) {
  if (s.face.lipsCovered) return;
  final top = s.all(s.face.upperLip);
  final bottom = s.all(s.face.mouth);
  if (top.length < 2 || bottom.length < 2) return;
  var shape = _band(g, top, bottom);
  final iu = s.all(s.face.innerUpperLip);
  final il = s.all(s.face.innerLowerLip);
  Path? inner;
  if (iu.length >= 2 && il.length >= 2) {
    final open = _dot(FaceGeometry.meanOf(il) - FaceGeometry.meanOf(iu), g.v);
    // 입을 벌렸으면(안쪽 두 선이 떨어져 있으면) 치아·입 속은 빼고 입술만 칠한다.
    if (open > g.unit * 0.02) {
      inner = _band(g, iu, il);
      shape = Path.combine(PathOperation.difference, shape, inner);
    }
  }
  final a = p.amount;
  switch (finish) {
    case LipFinish.matte:
      _colorize(canvas, shape, g, 0.012, p.color, a * 0.9, depth: 0.45);
    case LipFinish.glossy:
      _colorize(canvas, shape, g, 0.012, p.color, a * 0.8, depth: 0.3);
      // 아랫입술 가운데 위쪽에 광택 한 덩어리 (원래 빛을 키운다 — 더하기).
      final bc = FaceGeometry.meanOf(bottom);
      final mid = inner == null
          ? FaceGeometry.meanOf([...top, ...bottom])
          : FaceGeometry.meanOf(s.all(s.face.innerLowerLip));
      final c = Offset.lerp(mid, bc, 0.4)!;
      final r = g.unit * 0.09;
      canvas
        ..save()
        ..clipPath(shape)
        ..drawOval(
          Rect.fromCenter(center: c, width: r * 2.4, height: r),
          g.blur(0.03)
            ..blendMode = BlendMode.plus
            ..color = Color.fromRGBO(255, 255, 255, 0.28 * a),
        )
        ..restore();
    case LipFinish.gradient:
      // 안쪽이 진하고 바깥으로 옅어지는 물든 입술: 가운데 타원만 칠하고 크게 흐린다.
      final c = FaceGeometry.meanOf([...top, ...bottom]);
      final w =
          (g.along(top.reduce((a, b) => g.along(a) > g.along(b) ? a : b)) -
                  g.along(top.reduce((a, b) => g.along(a) < g.along(b) ? a : b)))
              .abs();
      final h = (g.down(FaceGeometry.meanOf(bottom)) - g.down(FaceGeometry.meanOf(top))).abs();
      final core = Path()..addOval(Rect.fromCenter(center: c, width: w * 0.55, height: h * 0.8));
      canvas
        ..save()
        ..clipPath(shape);
      _colorize(canvas, core, g, 0.06, p.color, a, depth: 0.45);
      canvas.restore();
  }
}

void _blush(Canvas canvas, _Space s, _Geo g, MakeupPart p, Offset lc, Offset rc) {
  final oval = _smoothClosed(_ordered(s.all(s.face.oval)));
  for (final (side, eye, cheek) in [(-1.0, lc, s.face.leftCheek), (1.0, rc, s.face.rightCheek)]) {
    // 볼 점이 있으면 그것, 없으면 눈 아래 바깥쪽으로 짐작. 관자놀이 쪽으로 조금 올려 기울인다.
    final base = cheek.isNotEmpty ? s.at(FaceGeometry.meanOf(cheek)) : eye + g.v * (g.unit * 0.55);
    final c = base + g.u * (side * g.unit * 0.04) - g.v * (g.unit * 0.05);
    final angle = math.atan2(g.u.dy, g.u.dx) + side * 0.25;
    final shape = Path()
      ..addOval(Rect.fromCenter(center: Offset.zero, width: g.unit * 0.62, height: g.unit * 0.36));
    final placed = shape.transform(_rotateAt(c, angle));
    canvas
      ..save()
      ..clipPath(oval);
    _colorize(canvas, placed, g, 0.14, p.color, p.amount * 0.55, depth: 0.15);
    canvas.restore();
  }
}

Float64List _rotateAt(Offset c, double a) {
  final cs = math.cos(a);
  final sn = math.sin(a);
  return Float64List.fromList([cs, sn, 0, 0, -sn, cs, 0, 0, 0, 0, 1, 0, c.dx, c.dy, 0, 1]);
}

/// 둘레 점을 가운데 기준 각도 순으로 (모양 순서를 몰라도 닫힌 길이 꼬이지 않게).
List<Offset> _ordered(List<Offset> ps) {
  if (ps.length < 3) return ps;
  final c = FaceGeometry.meanOf(ps);
  return [...ps]..sort(
    (a, b) => math.atan2(a.dy - c.dy, a.dx - c.dx).compareTo(math.atan2(b.dy - c.dy, b.dx - c.dx)),
  );
}

void _shadow(
  Canvas canvas,
  _Geo g,
  MakeupPart p,
  List<Offset> eye,
  Offset ec,
  List<Offset> browBottom,
  List<Offset> browTop,
  double side,
) {
  if (eye.length < 3) return;
  final eyeShape = _smoothClosed(_ordered(eye));
  final eb = eyeShape.getBounds();
  final eyeW = eb.width.clamp(g.unit * 0.2, g.unit);
  // 눈꺼풀 ~ 눈썹 아래 거리의 40~45% 까지 (근거: engine_makeup 2장). 눈썹 점이 없으면 눈 폭으로 짐작.
  final brow = browBottom.isNotEmpty ? browBottom : browTop;
  final lid = brow.isEmpty ? eyeW * 0.5 : (g.down(ec) - g.down(FaceGeometry.meanOf(brow))).abs();
  final h = (lid * 0.9).clamp(eyeW * 0.25, eyeW * 0.8);
  // 바깥쪽이 더 진하게: 가운데를 바깥으로 조금 옮긴다.
  final c = ec - g.v * (h * 0.45) + g.u * (side * eyeW * 0.08);
  final angle = math.atan2(g.u.dy, g.u.dx);
  final lidShape = Path()
    ..addOval(Rect.fromCenter(center: Offset.zero, width: eyeW * 1.25, height: h * 1.2));
  final shape = Path.combine(
    PathOperation.difference,
    lidShape.transform(_rotateAt(c, angle)),
    eyeShape,
  );
  // 섀도는 주름이 살아야 해서 곱하기를 조금 더 (engine_makeup: 곱하기·소프트라이트).
  _colorize(canvas, shape, g, 0.06, p.color, p.amount * 0.6, depth: 0.5);
}

void _brow(
  Canvas canvas,
  _Geo g,
  MakeupPart p,
  List<Offset> top,
  List<Offset> bottom,
  List<Offset> eye,
) {
  if (top.length < 2) return;
  var low = bottom;
  if (low.length < 2) {
    // 아랫선이 없으면 윗선을 눈썹 두께(눈 사이 거리의 6%)만큼 아래로.
    low = [for (final q in top) q + g.v * (g.unit * 0.06)];
  }
  final shape = _band(g, top, low);
  // 눈썹은 대개 피부보다 조금 어두운 정도라 '색만 바꾸기'를 세게 쓰면 밝기는 그대로라 탁한 회색이 된다
  // (가상 얼굴 눈 확인 2026-12-24). 곱하기로 어둡게 물들이는 게 주, 색 바꾸기는 살짝.
  _colorize(canvas, shape, g, 0.02, p.color, p.amount * 0.7, depth: 0.9, hue: 0.2);
}

void _lens(Canvas canvas, _Geo g, MakeupPart p, List<Offset> eye, Offset ec) {
  if (eye.length < 3) return;
  final eyeShape = _smoothClosed(_ordered(eye));
  final b = eyeShape.getBounds();
  // 홍채 점이 없다 (ML Kit) → 눈 뜬 높이로 짐작. 홍채 지름 ≈ 눈 폭의 0.42 (검은자 크기), 뜬 높이로 가려진다.
  final eyeW = (g.along(Offset(b.right, b.top)) - g.along(Offset(b.left, b.top))).abs().clamp(
    1.0,
    g.unit,
  );
  final r = math.max(eyeW, b.width) * 0.21;
  final iris = Path()..addOval(Rect.fromCircle(center: ec, radius: r));
  final pupil = Path()..addOval(Rect.fromCircle(center: ec, radius: r * 0.4));
  final ring = Path.combine(PathOperation.difference, iris, pupil);
  canvas
    ..save()
    ..clipPath(eyeShape);
  _colorize(canvas, ring, g, 0.008, p.color, p.amount * 0.75, depth: 0.25);
  canvas.restore();
}

/// 입술이 가려졌나: 입술 안 붉은 기((R−G)/(R+G+B))가 볼보다 lipRednessMargin 넘게 크지 않으면 가려진 것으로 본다.
/// 가상 얼굴 9장 실측(2026-12-24): 보이는 입술 +0.06~+0.14, 손으로 가린 입술 −0.01. rgba 는 사진 바로 세운 그림 (RGBA 바이트).
const lipRednessMargin = 0.03;

bool lipsCoveredIn(Uint8List rgba, int w, int h, FaceGeometry f) {
  if (f.upperLip.length < 2 || f.mouth.length < 2 || w <= 0 || h <= 0) return false;
  double redAt(double x, double y) {
    final px = (x * w).round().clamp(0, w - 1);
    final py = (y * h).round().clamp(0, h - 1);
    final i = (py * w + px) * 4;
    final r = rgba[i].toDouble();
    final g = rgba[i + 1].toDouble();
    final b = rgba[i + 2].toDouble();
    return (r - g) / (r + g + b + 1);
  }

  List<Offset> byX(List<Offset> ps, {bool down = false}) =>
      [...ps]..sort((a, b) => down ? b.dx.compareTo(a.dx) : a.dx.compareTo(b.dx));
  final outer = [...byX(f.upperLip), ...byX(f.mouth, down: true)];
  final inner = f.innerUpperLip.length >= 2 && f.innerLowerLip.length >= 2
      ? [...byX(f.innerUpperLip), ...byX(f.innerLowerLip, down: true)]
      : const <Offset>[];
  var l = 1.0;
  var t = 1.0;
  var r = 0.0;
  var b = 0.0;
  for (final p in outer) {
    l = math.min(l, p.dx);
    r = math.max(r, p.dx);
    t = math.min(t, p.dy);
    b = math.max(b, p.dy);
  }
  var sum = 0.0;
  var n = 0;
  const steps = 24;
  for (var j = 0; j <= steps; j++) {
    for (var i = 0; i <= steps; i++) {
      final p = Offset(l + (r - l) * i / steps, t + (b - t) * j / steps);
      if (!_inside(p, outer) || (inner.isNotEmpty && _inside(p, inner))) continue;
      sum += redAt(p.dx, p.dy);
      n++;
    }
  }
  if (n < 6) return false;
  final cheeks = [...f.leftCheek, ...f.rightCheek];
  if (cheeks.isEmpty) return false;
  var cs = 0.0;
  var cn = 0;
  final d = (r - l) * 0.06;
  for (final c in cheeks) {
    for (final o in [Offset.zero, Offset(d, 0), Offset(-d, 0), Offset(0, d), Offset(0, -d)]) {
      cs += redAt(c.dx + o.dx, c.dy + o.dy);
      cn++;
    }
  }
  return sum / n - cs / cn <= lipRednessMargin;
}

/// 점이 다각형 안에 있나 (짝수-홀수 규칙).
bool _inside(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i];
    final b = poly[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}
