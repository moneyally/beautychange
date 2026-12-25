import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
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

/// 모양을 고르는 부위 (아이라인·속눈썹): 모양 이름 + 세기 0~1.
@immutable
class MakeupStyle {
  const new(this.style, this.amount);

  final String style;
  final double amount;

  @override
  bool operator ==(Object other) =>
      other is MakeupStyle && other.style == style && other.amount == amount;

  @override
  int get hashCode => Object.hash(style, amount);
}

/// 글리터 메이크업: 부위(eyelid·under_eye·cheek·lip) · 색 · 양 0~1 · 알갱이 크기 0~1.
@immutable
class GlitterLook {
  const new(this.area, this.color, this.amount, this.size);

  final String area;
  final Color color;
  final double amount;
  final double size;

  @override
  bool operator ==(Object other) =>
      other is GlitterLook &&
      other.area == area &&
      other.color == color &&
      other.amount == amount &&
      other.size == size;

  @override
  int get hashCode => Object.hash(area, color, amount, size);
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
    this.darkCircle = 0,
    this.aegyo = 0,
    this.teeth = 0,
    this.contourShade = 0,
    this.contourHighlight = 0,
    this.eyeliner,
    this.lashes,
    this.glitter,
  });

  static const none = MakeupRecipe();

  final MakeupPart? lip;
  final LipFinish lipFinish;
  final MakeupPart? blush;
  final MakeupPart? shadow;
  final MakeupPart? brow;
  final MakeupPart? lens;

  /// 얼굴 부위 보정 0~1 (화장과 같은 층에 그린다): 눈 밑 그늘 밝히기 · 치아 미백 · 컨투어(그늘·하이라이트).
  final double darkCircle;

  /// 애교살: 아래 눈꺼풀 바로 밑을 도톰하게 (밝은 살 + 그 아래 옅은 그늘).
  final double aegyo;
  final double teeth;
  final double contourShade;
  final double contourHighlight;
  final MakeupStyle? eyeliner;
  final MakeupStyle? lashes;
  final GlitterLook? glitter;

  List<MakeupPart?> get _parts => [lip, blush, shadow, brow, lens];
  List<double> get _amounts => [darkCircle, aegyo, teeth, contourShade, contourHighlight];

  bool get isEmpty =>
      _parts.every((p) => p == null || p.amount <= 0) &&
      _amounts.every((a) => a <= 0) &&
      (eyeliner?.amount ?? 0) <= 0 &&
      (lashes?.amount ?? 0) <= 0 &&
      (glitter?.amount ?? 0) <= 0;

  @override
  bool operator ==(Object other) =>
      other is MakeupRecipe &&
      other.lipFinish == lipFinish &&
      listEquals(other._parts, _parts) &&
      listEquals(other._amounts, _amounts) &&
      other.eyeliner == eyeliner &&
      other.lashes == lashes &&
      other.glitter == glitter;

  @override
  int get hashCode => Object.hash(
    lipFinish,
    Object.hashAll(_parts),
    Object.hashAll(_amounts),
    eyeliner,
    lashes,
    glitter,
  );
}

/// 메이크업 룩 (tools.yaml makeup.look 의 선택지마다): 부위 값 묶음. 세기 막대가 전부를 같이 줄이고 키운다.
/// 기본은 '티 안 나게' — 각 부위 세기를 낮게 (조사 retouch_women_apps 5장 1번).
const Map<String, MakeupRecipe> makeupLooks = {
  'daily': MakeupRecipe(
    lip: MakeupPart(Color(0xFFD9707F), 0.45),
    blush: MakeupPart(Color(0xFFF4A3A8), 0.35),
    shadow: MakeupPart(Color(0xFFD1A58C), 0.35),
    brow: MakeupPart(Color(0xFF5E4636), 0.3),
  ),
  'coral': MakeupRecipe(
    lip: MakeupPart(Color(0xFFE8846E), 0.6),
    lipFinish: LipFinish.glossy,
    blush: MakeupPart(Color(0xFFF29E7E), 0.45),
    shadow: MakeupPart(Color(0xFFC78A7A), 0.4),
    brow: MakeupPart(Color(0xFF5E4636), 0.3),
  ),
  'rosy': MakeupRecipe(
    lip: MakeupPart(Color(0xFFC8506A), 0.6),
    lipFinish: LipFinish.gradient,
    blush: MakeupPart(Color(0xFFE8858F), 0.45),
    shadow: MakeupPart(Color(0xFF8F5E58), 0.4),
    brow: MakeupPart(Color(0xFF4A3A32), 0.35),
  ),
  'mlbb': MakeupRecipe(
    lip: MakeupPart(Color(0xFFC2675A), 0.35),
    blush: MakeupPart(Color(0xFFF2B5A0), 0.25),
    shadow: MakeupPart(Color(0xFFC99A82), 0.25),
  ),
  'glam': MakeupRecipe(
    lip: MakeupPart(Color(0xFFB0233F), 0.75),
    blush: MakeupPart(Color(0xFFD8848F), 0.35),
    shadow: MakeupPart(Color(0xFF6E4A3E), 0.55),
    brow: MakeupPart(Color(0xFF2E2622), 0.45),
    eyeliner: MakeupStyle('wing', 0.8),
    lashes: MakeupStyle('volume', 0.7),
  ),
};

/// 이 렌더러가 그리는 화장 도구.
const makeupTools = {
  'makeup.lip',
  'makeup.blush',
  'makeup.eyeshadow',
  'makeup.brow',
  'makeup.lens',
  'makeup.contour',
  'skin.darkcircle',
  'face.eyes.aegyo',
  'skin.teeth',
  'makeup.eyeliner',
  'makeup.lashes',
  'makeup.glitter',
  'makeup.look',
};

/// "#RRGGBB" → 색. 모르는 값이면 null (그 부위를 그리지 않는다).
Color? parseHexColor(Object? v) {
  if (v is! String) return null;
  final m = RegExp(r'^#?([0-9a-fA-F]{6})$').firstMatch(v.trim());
  if (m == null) return null;
  return Color(0xFF000000 | int.parse(m.group(1)!, radix: 16));
}

/// 계획에서 화장 값만. [face] 면 그 얼굴에 보이는 값 (ADR 0037).
MakeupRecipe makeupOf(RenderPlan plan, {int? face}) {
  MakeupPart? lip;
  var finish = LipFinish.matte;
  MakeupPart? blush;
  MakeupPart? shadow;
  MakeupPart? brow;
  MakeupPart? lens;
  var dark = 0.0;
  var aegyo = 0.0;
  var teeth = 0.0;
  var shade = 0.0;
  var highlight = 0.0;
  double unit(Object? v) => (((v as num?) ?? 0) / 100).clamp(0.0, 1.0);
  MakeupStyle? liner;
  MakeupStyle? lashes;
  GlitterLook? glitter;
  MakeupStyle? styled(Map<String, Object?> p, String fallback) {
    final a = unit(p['amount']);
    final st = p['style'];
    return a <= 0 ? null : MakeupStyle(st is String ? st : fallback, a);
  }

  MakeupPart? part(Map<String, Object?> p) {
    final c = parseHexColor(p['color']);
    final a = (((p['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
    return c == null || a <= 0 ? null : MakeupPart(c, a);
  }

  for (final s in plan.stepsFor(face)) {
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
      case 'beauty.auto':
        // 원탭 보정 묶음(live_heal.dart beautyAuto). 단계 안 순서상 원탭(0)이 눈 밑(20)·치아(60)보다 먼저 — 따로 고치면 그 값.
        final k = unit(s.params['amount']);
        dark = beautyAuto.darkCircle * k;
        teeth = beautyAuto.teeth * k;
      case 'skin.darkcircle':
        dark = unit(s.params['amount']);
      case 'face.eyes.aegyo':
        aegyo = unit(s.params['amount']);
      case 'skin.teeth':
        teeth = unit(s.params['amount']);
      case 'makeup.look':
        // 룩 = 부위 값 묶음 × 세기. 계획은 단계 안 순서(sub)대로라 룩(1)이 부위(10~)보다 먼저 —
        // 부위를 따로 고치면 그 부위만 덮어쓴다.
        final look = makeupLooks[s.params['look']] ?? makeupLooks['daily']!;
        final k = unit(s.params['amount']);
        MakeupPart? scaled(MakeupPart? p) =>
            p == null || k <= 0 ? null : MakeupPart(p.color, p.amount * k);
        lip = scaled(look.lip);
        finish = look.lipFinish;
        blush = scaled(look.blush);
        shadow = scaled(look.shadow);
        brow = scaled(look.brow);
        if (look.eyeliner case final e? when k > 0) liner = MakeupStyle(e.style, e.amount * k);
        if (look.lashes case final e? when k > 0) lashes = MakeupStyle(e.style, e.amount * k);
      case 'makeup.eyeliner':
        liner = styled(s.params, 'natural');
      case 'makeup.lashes':
        lashes = styled(s.params, 'natural');
      case 'makeup.glitter':
        final c = parseHexColor(s.params['color']);
        final a = unit(s.params['amount']);
        final area = s.params['area'];
        glitter = c == null || a <= 0
            ? null
            : GlitterLook(area is String ? area : 'eyelid', c, a, unit(s.params['size']));
      case 'makeup.contour':
        shade = unit(s.params['shade']);
        highlight = unit(s.params['highlight']);
    }
  }
  return MakeupRecipe(
    lip: lip,
    lipFinish: finish,
    blush: blush,
    shadow: shadow,
    brow: brow,
    lens: lens,
    darkCircle: dark,
    aegyo: aegyo,
    teeth: teeth,
    contourShade: shade,
    contourHighlight: highlight,
    eyeliner: liner,
    lashes: lashes,
    glitter: glitter,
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

/// 섞는 법별로 그릴 것을 모았다가 한 층씩 얹는다.
///
/// 사진과 섞는 층(색만 바꾸기·곱하기…) 하나마다 그래픽 칩이 화면 전체를 한 번 복사해 읽는다. 부위마다 따로 섞으면
/// 얼굴 하나에 서른 번쯤이라 폰이 뜨거워지고, 아이폰 흉내 폰에서는 시간 초과로 앱이 꺼졌다 (2026-12-25).
/// 모으면 얼굴이 몇이든 [layers] 만큼만 섞는다.
class MakeupStage {
  static const List<BlendMode> _order = [
    BlendMode.overlay,
    BlendMode.softLight,
    BlendMode.color,
    BlendMode.multiply,
    BlendMode.screen,
  ];

  /// 아무리 많이 칠해도 사진과 섞는 층은 이만큼까지.
  static int get layers => _order.length;

  final _draws = <BlendMode, List<void Function(Canvas c)>>{};
  final _bounds = <BlendMode, Rect>{};
  final _clips = <Path>[];

  /// 섞기를 다 마친 뒤 위에 바로 더하는 빛 (립 광택).
  final _shine = <void Function(Canvas c)>[];

  void add(BlendMode mode, Rect bounds, void Function(Canvas c) draw) {
    assert(_order.contains(mode), '섞는 차례에 없는 법: $mode');
    final clips = [..._clips];
    (_draws[mode] ??= []).add((c) {
      if (clips.isEmpty) return draw(c);
      c.save();
      clips.forEach(c.clipPath);
      draw(c);
      c.restore();
    });
    _bounds[mode] = _bounds[mode]?.expandToInclude(bounds) ?? bounds;
  }

  /// [body] 에서 더하는 것은 [path] 안에만 그린다.
  void within(Path path, void Function() body) {
    _clips.add(path);
    body();
    _clips.removeLast();
  }

  /// 모은 것을 [size] 칸 안에 그린다.
  void paint(Canvas canvas, Size size) {
    if (_draws.isEmpty && _shine.isEmpty) return;
    canvas
      ..save()
      ..clipRect(Offset.zero & size);
    for (final mode in _order) {
      final draws = _draws[mode];
      if (draws == null) continue;
      canvas.saveLayer(_bounds[mode], Paint()..blendMode = mode);
      for (final draw in draws) {
        draw(canvas);
      }
      canvas.restore();
    }
    for (final draw in _shine) {
      draw(canvas);
    }
    canvas.restore();
  }
}

/// 화장을 [size] 칸에 그린다 (톤·필터 다음, 효과 앞). [faces] 는 원본 바로 세운 그림 기준 0~1.
/// [toOut] 은 원본 0~1 자리 → 결과 칸 픽셀 (LiveRecipe.baseToOut). [reshape] 는 사진에 건 얼굴형,
/// [after] 는 그 뒤에 더 휜 것 (손으로 다듬기).
void paintMakeup(
  Canvas canvas,
  Size size,
  MakeupRecipe m,
  List<FaceGeometry> faces, {
  required int baseW,
  required int baseH,
  required Offset Function(double x, double y) toOut,
  Reshape reshape = noReshape,
  List<LocalWarp> after = const [],
}) {
  final stage = MakeupStage();
  addMakeup(
    stage,
    m,
    faces,
    baseW: baseW,
    baseH: baseH,
    toOut: toOut,
    reshape: reshape,
    after: after,
  );
  stage.paint(canvas, size);
}

/// 그릴 화장을 [stage] 에 모은다. 사람마다 화장이 달라도 한 [stage] 에 모아 한 번에 섞는다.
void addMakeup(
  MakeupStage stage,
  MakeupRecipe m,
  List<FaceGeometry> faces, {
  required int baseW,
  required int baseH,
  required Offset Function(double x, double y) toOut,
  Reshape reshape = noReshape,
  List<LocalWarp> after = const [],
}) {
  if (m.isEmpty) return;
  for (final face in faces) {
    if (!face.usable) continue;
    final warps = [
      if (reshape != noReshape)
        ...orderedWarps(faceWarps(face, reshape, Size(baseW.toDouble(), baseH.toDouble()))),
      ...after,
    ];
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
    // 얼굴 부위 보정 먼저 (피부 단계), 그 위에 화장.
    if (m.teeth > 0 && face.teeth != null) _teeth(stage, s, g, face.teeth!, m.teeth);
    if (m.darkCircle > 0) {
      _underEye(stage, g, le, lc, m.darkCircle);
      _underEye(stage, g, re, rc, m.darkCircle);
    }
    if (m.aegyo > 0) {
      _aegyo(stage, g, le, lc, -1, m.aegyo);
      _aegyo(stage, g, re, rc, 1, m.aegyo);
    }
    if (m.contourShade > 0 || m.contourHighlight > 0) {
      _contour(stage, s, g, lc, rc, m.contourShade, m.contourHighlight);
    }
    if (m.blush case final p?) _blush(stage, s, g, p, lc, rc);
    if (m.shadow case final p?) {
      _shadow(stage, g, p, le, lc, s.all(face.leftBrowBottom), s.all(face.leftBrow), -1);
      _shadow(stage, g, p, re, rc, s.all(face.rightBrowBottom), s.all(face.rightBrow), 1);
    }
    if (m.brow case final p?) {
      _brow(stage, g, p, s.all(face.leftBrow), s.all(face.leftBrowBottom), -1);
      _brow(stage, g, p, s.all(face.rightBrow), s.all(face.rightBrowBottom), 1);
    }
    if (m.eyeliner case final p?) {
      _liner(stage, g, p, le, lc, -1);
      _liner(stage, g, p, re, rc, 1);
    }
    if (m.lashes case final p?) {
      _lashes(stage, g, p, le, lc, -1);
      _lashes(stage, g, p, re, rc, 1);
    }
    if (m.lens case final p?) {
      _lens(stage, g, p, le, lc);
      _lens(stage, g, p, re, rc);
    }
    if (m.lip case final p?) _lip(stage, s, g, p, m.lipFinish);
    if (m.glitter case final p?) _glitter(stage, s, g, p, le, lc, re, rc);
  }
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
  MakeupStage stage,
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
    stage.add(
      BlendMode.color,
      bounds,
      (c) => c.drawPath(shape, g.blur(feather)..color = color.withValues(alpha: a * hue)),
    );
  }
  if (depth > 0) {
    final lum = color.computeLuminance();
    // 밝은 색(코랄·누드)은 곱하기를 줄인다 — 사진을 탁하게 어둡히지 않게.
    final d = depth * (1 - lum).clamp(0.0, 1.0);
    if (d > 0.01) {
      stage.add(
        BlendMode.multiply,
        bounds,
        (c) => c.drawPath(shape, g.blur(feather)..color = color.withValues(alpha: a * d)),
      );
    }
  }
}

void _lip(MakeupStage stage, _Space s, _Geo g, MakeupPart p, LipFinish finish) {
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
      _stain(stage, g, shape, top, bottom, p.color, a);
    case LipFinish.glossy:
      _stain(stage, g, shape, top, bottom, p.color, a * 0.85);
      // 아랫입술 가운데 위쪽에 광택 한 덩어리 (원래 빛을 키운다 — 더하기).
      final bc = FaceGeometry.meanOf(bottom);
      final mid = inner == null
          ? FaceGeometry.meanOf([...top, ...bottom])
          : FaceGeometry.meanOf(s.all(s.face.innerLowerLip));
      final c = Offset.lerp(mid, bc, 0.4)!;
      final r = g.unit * 0.09;
      final lips = shape;
      stage._shine.add(
        (canvas) => canvas
          ..save()
          ..clipPath(lips)
          ..drawOval(
            Rect.fromCenter(center: c, width: r * 2.4, height: r),
            g.blur(0.03)
              ..blendMode = BlendMode.plus
              ..color = Color.fromRGBO(255, 255, 255, 0.28 * a),
          )
          ..restore(),
      );
    case LipFinish.gradient:
      // 안쪽이 진하고 바깥으로 옅어지는 물든 입술: 가운데 타원만 칠하고 크게 흐린다.
      final c = FaceGeometry.meanOf([...top, ...bottom]);
      final w =
          (g.along(top.reduce((a, b) => g.along(a) > g.along(b) ? a : b)) -
                  g.along(top.reduce((a, b) => g.along(a) < g.along(b) ? a : b)))
              .abs();
      final h = (g.down(FaceGeometry.meanOf(bottom)) - g.down(FaceGeometry.meanOf(top))).abs();
      final core = Path()..addOval(Rect.fromCenter(center: c, width: w * 0.55, height: h * 0.8));
      stage.within(shape, () {
        _colorize(stage, core, g, 0.06, p.color, a, depth: 0.45);
      });
  }
}

/// 입술 물들이기: 전체는 옅게, 두 입술이 맞닿는 안쪽으로 갈수록 진하게. 한 색으로 꽉 채우면 원래 있던 명암·혈색이
/// 사라져 스티커처럼 뜬다 (오너 2026-12-25). 가장자리는 넉넉히 흐려 입술선 밖으로 띠가 생기지 않게.
void _stain(
  MakeupStage stage,
  _Geo g,
  Path shape,
  List<Offset> top,
  List<Offset> bottom,
  Color color,
  double a,
) {
  _colorize(stage, shape, g, 0.02, color, a * 0.6, depth: 0.3);
  final c = FaceGeometry.meanOf([...top, ...bottom]);
  // 입술 모양 그대로 세로로만 줄인 안쪽 칸 (입꼬리까지 따라간다).
  Offset inward(Offset p) {
    final d = p - c;
    return c + g.u * (_dot(d, g.u) * 0.86) + g.v * (_dot(d, g.v) * 0.42);
  }

  stage.within(shape, () {
    _colorize(
      stage,
      _band(g, [for (final p in top) inward(p)], [for (final p in bottom) inward(p)]),
      g,
      0.04,
      color,
      a * 0.55,
      depth: 0.6,
    );
  });
}

void _blush(MakeupStage stage, _Space s, _Geo g, MakeupPart p, Offset lc, Offset rc) {
  final oval = _smoothClosed(_ordered(s.all(s.face.oval)));
  for (final (side, eye, cheek) in [(-1.0, lc, s.face.leftCheek), (1.0, rc, s.face.rightCheek)]) {
    // 볼 점이 있으면 그것, 없으면 눈 아래 바깥쪽으로 짐작. 관자놀이 쪽으로 조금 올려 기울인다.
    final base = cheek.isNotEmpty ? s.at(FaceGeometry.meanOf(cheek)) : eye + g.v * (g.unit * 0.55);
    final c = base + g.u * (side * g.unit * 0.04) - g.v * (g.unit * 0.05);
    final angle = math.atan2(g.u.dy, g.u.dx) + side * 0.25;
    final shape = Path()
      ..addOval(Rect.fromCenter(center: Offset.zero, width: g.unit * 0.62, height: g.unit * 0.36));
    final placed = shape.transform(_rotateAt(c, angle));
    stage.within(oval, () {
      _colorize(stage, placed, g, 0.14, p.color, p.amount * 0.55, depth: 0.15);
    });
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
  MakeupStage stage,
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
  _colorize(stage, shape, g, 0.06, p.color, p.amount * 0.6, depth: 0.5);
}

/// 눈썹: 있는 털을 살려 진하게 한다. 앞머리는 옅고 산·꼬리로 갈수록 진하게, 그 위에 가는 털을 결대로 얹는다.
/// 예전엔 칸 전체를 곱하기로 칠해 털 사이 살까지 똑같이 어두워져 회색 띠가 됐다 (오너 2026-12-25).
/// 오버레이는 어두운 털은 크게, 밝은 살은 조금만 어둡게 해서 결이 또렷해진다.
void _brow(
  MakeupStage stage,
  _Geo g,
  MakeupPart p,
  List<Offset> top,
  List<Offset> bottom,
  double side,
) {
  if (top.length < 2) return;
  var low = bottom;
  if (low.length < 2) {
    // 아랫선이 없으면 윗선을 눈썹 두께(눈 사이 거리의 6%)만큼 아래로.
    low = [for (final q in top) q + g.v * (g.unit * 0.06)];
  }
  // 안쪽(코 쪽) → 바깥쪽.
  List<Offset> outward(List<Offset> ps) =>
      [...ps]..sort((a, b) => (side * g.along(a)).compareTo(side * g.along(b)));
  final up = outward(top);
  final down = outward(low);
  final shape = _band(g, up, down);
  final front = (up.first + down.first) / 2;
  final tail = (up.last + down.last) / 2;
  final bounds = shape.getBounds().inflate(g.unit * 0.12);
  // 오버레이는 살의 붉은 기까지 키워 주황 눈썹이 된다 → 진하기는 무채색으로 올리고, 고른 색은 따로 옅게 입힌다.
  final l = p.color.computeLuminance();
  final gray = (255 * math.pow(l, 1 / 2.2)).round().clamp(0, 255);
  final dark = Color.lerp(p.color, Color.fromARGB(255, gray, gray, gray), 0.6)!;
  final upLine = (Path()..addPolygon(up, false)).computeMetrics().firstOrNull;
  final downLine = (Path()..addPolygon(down, false)).computeMetrics().firstOrNull;
  if (upLine == null || downLine == null) return;
  // 길이의 [from] 부터 꼬리까지. 겹쳐 칠해 뒤로 갈수록 진하게 한다. 기울어진 그라데이션을 쓰지 않는 까닭:
  // 안드로이드 OpenGLES 에서 폰이 멈췄다 (2026-12-25, ADR 0035 보탬 4).
  Path tailFrom(double from) {
    List<Offset> part(PathMetric line) => [
      for (var i = 0; i <= 6; i++)
        ?line.getTangentForOffset(line.length * (from + (1 - from) * i / 6))?.position,
    ];
    return _band(g, part(upLine), part(downLine));
  }

  final steps = [(shape, 0.15), (tailFrom(0.18), 0.3), (tailFrom(0.36), 0.4), (tailFrom(0.6), 0.3)];
  for (final (mode, color, k) in [
    (BlendMode.overlay, dark, 0.8),
    (BlendMode.softLight, dark, 0.5),
    (BlendMode.color, p.color, 0.35),
  ]) {
    stage.add(mode, bounds, (c) {
      for (final (part, share) in steps) {
        c.drawPath(part, g.blur(0.03)..color = color.withValues(alpha: p.amount * k * share));
      }
    });
  }
  // 털: 앞은 위로 서고 꼬리로 갈수록 눕는다. 자리·길이·각도는 고정 난수 (미리보기와 저장이 같게).
  final rnd = math.Random(side < 0 ? 5 : 9);
  final hairs = Path();
  const count = 42;
  for (var i = 0; i < count; i++) {
    final t = 0.06 + 0.9 * (i + rnd.nextDouble()) / count;
    final a = upLine.getTangentForOffset(upLine.length * t)?.position;
    final b = downLine.getTangentForOffset(downLine.length * t)?.position;
    if (a == null || b == null) continue;
    final along = (tail - front) / math.max(1, (tail - front).distance);
    final thick = (a - b).distance;
    // 아랫선 쪽에서 돋아 위·바깥으로. 뒤쪽 절반은 윗선에서 아래로 내려오는 털도 섞는다.
    final fall = t > 0.45 && rnd.nextBool();
    final root = Offset.lerp(b, a, fall ? 0.75 : 0.1 + 0.4 * rnd.nextDouble())!;
    final lean = 0.5 + 0.9 * t + 0.25 * (rnd.nextDouble() - 0.5);
    final dir = along * math.sin(lean) - g.v * ((fall ? -0.5 : 1) * math.cos(lean));
    final l = math.max(thick, g.unit * 0.04) * (0.55 + 0.35 * rnd.nextDouble());
    _hair(
      hairs,
      root,
      root + dir * (l * 0.55) + along * (l * 0.04),
      root + dir * l,
      g.unit * 0.0055,
    );
  }
  stage.add(
    BlendMode.multiply,
    bounds,
    (c) => c..drawPath(hairs, g.blur(0.0016)..color = p.color.withValues(alpha: 0.42 * p.amount)),
  );
}

/// 털 한 올: 뿌리는 [width], 끝은 뾰족한 곡선 모양을 [out] 에 더한다.
void _hair(Path out, Offset root, Offset ctrl, Offset tip, double width) {
  const steps = 6;
  final left = <Offset>[];
  final right = <Offset>[];
  for (var i = 0; i <= steps; i++) {
    final t = i / steps;
    final m = 1 - t;
    final at = root * (m * m) + ctrl * (2 * m * t) + tip * (t * t);
    final d = (ctrl - root) * m + (tip - ctrl) * t;
    final n = Offset(-d.dy, d.dx) / math.max(1e-6, d.distance);
    final w = width / 2 * math.pow(m, 0.8);
    left.add(at + n * w);
    right.add(at - n * w);
  }
  out.addPolygon([...left, ...right.reversed], true);
}

void _lens(MakeupStage stage, _Geo g, MakeupPart p, List<Offset> eye, Offset ec) {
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
  stage.within(eyeShape, () {
    _colorize(stage, ring, g, 0.008, p.color, p.amount * 0.75, depth: 0.25);
  });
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

/// 눈 밑 그늘: 아래 눈꺼풀 밑 반달을 따뜻한 빛으로 살짝 밝힌다 (스크린 섞기 — 어두운 곳일수록 더 밝아지고 밝은 곳은 거의 그대로).
/// 눈 뜬 자리는 뺀다. 크게 흐려 경계가 안 보이게.
void _underEye(MakeupStage stage, _Geo g, List<Offset> eye, Offset ec, double a) {
  if (eye.length < 3) return;
  final eyeShape = _smoothClosed(_ordered(eye));
  final b = eyeShape.getBounds();
  final eyeW = math.max(b.width, b.height).clamp(g.unit * 0.25, g.unit);
  final c = ec + g.v * (eyeW * 0.4);
  final angle = math.atan2(g.u.dy, g.u.dx);
  final moon = Path()
    ..addOval(Rect.fromCenter(center: Offset.zero, width: eyeW * 1.1, height: eyeW * 0.42));
  final shape = Path.combine(
    PathOperation.difference,
    moon.transform(_rotateAt(c, angle)),
    eyeShape.transform(_scaleAt(ec, 1.15)),
  );
  final bounds = shape.getBounds().inflate(g.unit * 0.2);
  stage.add(
    BlendMode.screen,
    bounds,
    (c) => c..drawPath(shape, g.blur(0.05)..color = Color.fromRGBO(255, 222, 200, 0.32 * a)),
  );
}

/// 애교살: 아래 눈꺼풀을 따라 도톰한 살(밝게) 한 줄, 그 아래 경계에 옅은 그늘 한 줄. 양 끝은 가늘게 사라진다.
/// 눈 밑 그늘 밝히기(_underEye)보다 좁고 눈에 붙어 있다 — 넓게 밝히면 부은 눈처럼 보인다.
void _aegyo(MakeupStage stage, _Geo g, List<Offset> eye, Offset ec, double side, double a) {
  final lid = _lowerLid(g, eye, ec, side);
  if (lid.length < 4) return;
  final xs = [for (final p in eye) g.along(p)];
  final eyeW = (xs.reduce(math.max) - xs.reduce(math.min)).clamp(g.unit * 0.2, g.unit);
  // 눈꺼풀을 [k] × 눈 폭만큼 내린 선. 양 끝(t=0·1)은 덜 내려와 눈꼬리로 모인다.
  List<Offset> under(double k) => [
    for (final (i, p) in lid.indexed)
      p + g.v * (eyeW * k * (0.35 + 0.65 * math.sin(math.pi * (i + 0.5) / lid.length))),
  ];
  final pad = _band(g, under(0.05), under(0.2));
  final crease = Path()..addPolygon(under(0.22), false);
  final bounds = pad.getBounds().inflate(g.unit * 0.12);
  stage
    ..add(
      BlendMode.multiply,
      bounds,
      (c) => c
        ..drawPath(
          crease,
          g.blur(0.022)
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = eyeW * 0.05
            ..color = Color.fromRGBO(196, 140, 124, 0.38 * a),
        ),
    )
    ..add(
      BlendMode.softLight,
      bounds,
      (c) => c..drawPath(pad, g.blur(0.016)..color = Color.fromRGBO(255, 240, 230, 0.62 * a)),
    );
}

Float64List _scaleAt(Offset c, double k) => Float64List.fromList([
  k,
  0,
  0,
  0,
  0,
  k,
  0,
  0,
  0,
  0,
  1,
  0,
  c.dx * (1 - k),
  c.dy * (1 - k),
  0,
  1,
]);

/// 치아 미백: 사진에서 이로 보인 칸만(얼굴 찾을 때 잰 격자) 노란 기를 빼고(색 바꾸기 = 무채색) 조금 밝힌다.
/// 잇몸·입술·혀는 격자에 안 들어가서 그대로.
void _teeth(MakeupStage stage, _Space s, _Geo g, TeethMask m, double a) {
  final cw = m.box.width / m.cols;
  final ch = m.box.height / m.rows;
  final cells = <(Path, double)>[];
  for (var j = 0; j < m.rows; j++) {
    for (var i = 0; i < m.cols; i++) {
      final v = m.alpha[j * m.cols + i];
      if (v == 0) continue;
      final x = m.box.left + i * cw;
      final y = m.box.top + j * ch;
      final quad = Path()
        ..addPolygon([
          s.at(Offset(x, y)),
          s.at(Offset(x + cw, y)),
          s.at(Offset(x + cw, y + ch)),
          s.at(Offset(x, y + ch)),
        ], true);
      cells.add((quad, v / 255));
    }
  }
  if (cells.isEmpty) return;
  var bounds = cells.first.$1.getBounds();
  for (final (p, _) in cells) {
    bounds = bounds.expandToInclude(p.getBounds());
  }
  bounds = bounds.inflate(g.unit * 0.05);
  void layer(BlendMode mode, Color color, double k) {
    stage.add(mode, bounds, (c) {
      for (final (p, v) in cells) {
        c.drawPath(p, g.blur(0.006)..color = color.withValues(alpha: (v * a * k).clamp(0.0, 1.0)));
      }
    });
  }

  layer(BlendMode.color, const Color(0xFFF2F2F0), 0.85);
  layer(BlendMode.screen, const Color(0xFFFFFFFF), 0.22);
}

/// 컨투어: 광대 아래·콧볼 옆은 회갈색으로 곱하기(그늘), 콧대·광대 위는 스크린(빛). 크게 흐린다 (두 눈 사이 8~10%).
/// 처음 값(그늘 0.4·흐림 0.07)은 가상 얼굴에서 볼에 얼룩처럼 보여 옅고 넓게 (2026-12-24 눈 확인).
void _contour(
  MakeupStage stage,
  _Space s,
  _Geo g,
  Offset lc,
  Offset rc,
  double shade,
  double highlight,
) {
  final oval = _smoothClosed(_ordered(s.all(s.face.oval)));
  final mid = (lc + rc) / 2;
  final angle = math.atan2(g.u.dy, g.u.dx);
  Path ellipse(Offset c, double w, double h, double turn) =>
      (Path()..addOval(Rect.fromCenter(center: Offset.zero, width: w, height: h))).transform(
        _rotateAt(c, angle + turn),
      );
  stage.within(oval, () {
    if (shade > 0) {
      final shadow = Path();
      for (final side in [-1.0, 1.0]) {
        final eye = side < 0 ? lc : rc;
        // 광대 아래: 귀 앞에서 입꼬리 쪽으로 비스듬히.
        shadow
          ..addPath(
            ellipse(
              eye + g.u * (side * g.unit * 0.32) + g.v * (g.unit * 0.62),
              g.unit * 0.55,
              g.unit * 0.16,
              side * 0.55,
            ),
            Offset.zero,
          )
          // 콧볼 옆 (가는 세로 그늘).
          ..addPath(
            ellipse(
              mid + g.u * (side * g.unit * 0.12) + g.v * (g.unit * 0.42),
              g.unit * 0.06,
              g.unit * 0.4,
              0,
            ),
            Offset.zero,
          );
      }
      final bounds = shadow.getBounds().inflate(g.unit * 0.3);
      stage.add(
        BlendMode.multiply,
        bounds,
        (c) => c..drawPath(shadow, g.blur(0.1)..color = Color.fromRGBO(150, 112, 96, 0.26 * shade)),
      );
    }
    if (highlight > 0) {
      final light = Path()
        ..addPath(ellipse(mid + g.v * (g.unit * 0.3), g.unit * 0.09, g.unit * 0.5, 0), Offset.zero);
      for (final side in [-1.0, 1.0]) {
        final eye = side < 0 ? lc : rc;
        light.addPath(
          ellipse(
            eye + g.u * (side * g.unit * 0.12) + g.v * (g.unit * 0.36),
            g.unit * 0.34,
            g.unit * 0.12,
            -side * 0.2,
          ),
          Offset.zero,
        );
      }
      final bounds = light.getBounds().inflate(g.unit * 0.3);
      stage.add(
        BlendMode.screen,
        bounds,
        (c) => c
          ..drawPath(light, g.blur(0.08)..color = Color.fromRGBO(255, 246, 236, 0.24 * highlight)),
      );
    }
  });
}

/// 치아 자리 찾기: 안쪽 입술 두 선 사이에서 밝고 덜 붉은 칸(이)만. 입을 다물었거나 이가 거의 안 보이면 null.
TeethMask? teethMaskIn(Uint8List rgba, int w, int h, FaceGeometry f) {
  if (f.innerUpperLip.length < 2 || f.innerLowerLip.length < 2 || w <= 0 || h <= 0) return null;
  List<Offset> byX(List<Offset> ps, {bool down = false}) =>
      [...ps]..sort((a, b) => down ? b.dx.compareTo(a.dx) : a.dx.compareTo(b.dx));
  final inner = [...byX(f.innerUpperLip), ...byX(f.innerLowerLip, down: true)];
  var l = 1.0;
  var t = 1.0;
  var r = 0.0;
  var b = 0.0;
  for (final p in inner) {
    l = math.min(l, p.dx);
    r = math.max(r, p.dx);
    t = math.min(t, p.dy);
    b = math.max(b, p.dy);
  }
  // 입이 벌어진 높이가 입 폭의 6% 안이면 다문 것.
  if (r <= l || (b - t) < (r - l) * 0.06) return null;
  const cols = 24;
  const rows = 10;
  final alpha = Uint8List(cols * rows);
  var teethCells = 0.0;
  for (var j = 0; j < rows; j++) {
    for (var i = 0; i < cols; i++) {
      var hit = 0;
      var n = 0;
      for (var sy = 0; sy < 3; sy++) {
        for (var sx = 0; sx < 3; sx++) {
          final p = Offset(
            l + (r - l) * (i + (sx + 0.5) / 3) / cols,
            t + (b - t) * (j + (sy + 0.5) / 3) / rows,
          );
          if (!_inside(p, inner)) continue;
          n++;
          final px = (p.dx * w).round().clamp(0, w - 1);
          final py = (p.dy * h).round().clamp(0, h - 1);
          final k = (py * w + px) * 4;
          final cr = rgba[k] / 255;
          final cg = rgba[k + 1] / 255;
          final cb = rgba[k + 2] / 255;
          final lum = 0.299 * cr + 0.587 * cg + 0.114 * cb;
          final mx = math.max(cr, math.max(cg, cb));
          final mn = math.min(cr, math.min(cg, cb));
          final sat = mx <= 0 ? 0.0 : (mx - mn) / mx;
          final red = (cr - cg) / (cr + cg + cb + 1e-6);
          // 이: 밝고(잇몸·혀·입 속 어둠 빼기) 채도 낮고 붉지 않다 (누런 이도 들어오게 채도 0.45 까지).
          if (lum > 0.42 && sat < 0.45 && red < 0.12) hit++;
        }
      }
      if (n == 0) continue;
      final v = hit / 9;
      alpha[j * cols + i] = (v * 255).round();
      teethCells += v;
    }
  }
  return teethCells < 6 ? null : TeethMask(Rect.fromLTRB(l, t, r, b), cols, rows, alpha);
}

/// 눈 윤곽의 위 눈꺼풀 선 (눈 안쪽 → 바깥쪽 순). [side] −1 = 왼눈(화면 왼쪽), 1 = 오른눈.
List<Offset> _upperLid(_Geo g, List<Offset> eye, Offset ec, double side) {
  // 안쪽(코 쪽)에서 바깥쪽으로: 왼눈은 u 가 커지는 쪽이 안쪽.
  return [
    for (final p in eye)
      if (g.down(p) <= g.down(ec)) p,
  ]..sort((a, b) => (side * g.along(a)).compareTo(side * g.along(b)));
}

List<Offset> _lowerLid(_Geo g, List<Offset> eye, Offset ec, double side) {
  return [
    for (final p in eye)
      if (g.down(p) > g.down(ec)) p,
  ]..sort((a, b) => (side * g.along(a)).compareTo(side * g.along(b)));
}

/// 아이라인: 위 눈꺼풀 선을 따라 안쪽은 가늘고 바깥으로 갈수록 두껍게, 눈꼬리에서 뾰족한 꼬리.
/// 꼬리 = 올린 꼬리(위·바깥) · 처진 꼬리(살짝 아래·바깥) · 자연스럽게(짧게). 진한 갈흑색을 곱하기로.
/// 처음엔 꼬리 끝 두께를 0 으로 띠에 이어 붙여 꼬리가 안 보이거나 안쪽으로 꺾인 삼각형이 됐다(눈 확인 2026-12-24) →
/// 띠 바깥 끝은 두께를 남기고, 꼬리는 그 두께를 밑변으로 한 뾰족한 삼각형으로 따로 잇는다.
void _liner(MakeupStage stage, _Geo g, MakeupStyle p, List<Offset> eye, Offset ec, double side) {
  final lid = _upperLid(g, eye, ec, side);
  // 위 눈꺼풀 점이 너무 적으면(윤곽이 덜 잡힌 눈) 선이 엉뚱한 데로 간다 — 그리지 않는다. ML Kit 은 눈 하나에 16점.
  if (lid.length < 5) return;
  final eyeW = (g.along(lid.last) - g.along(lid.first)).abs().clamp(g.unit * 0.2, g.unit);
  final out = g.u * side;
  final thick = eyeW * (p.style == 'natural' ? 0.03 : 0.045);
  final top = <Offset>[];
  for (var i = 0; i < lid.length; i++) {
    final t = i / (lid.length - 1);
    // 안쪽 끝만 가늘게 시작해서 바깥으로 두꺼워진다.
    final w = thick * (0.25 + 0.75 * t) * math.min(1, t * 4 + 0.15);
    top.add(lid[i] - g.v * w);
  }
  final corner = lid.last;
  final apex = switch (p.style) {
    'wing' => corner + out * (eyeW * 0.24) - g.v * (eyeW * 0.11),
    'puppy' => corner + out * (eyeW * 0.2) + g.v * (eyeW * 0.03),
    _ => corner + out * (eyeW * 0.06) - g.v * (eyeW * 0.01),
  };
  final shape = Path()..moveTo(lid.first.dx, lid.first.dy);
  for (final q in lid.skip(1)) {
    shape.lineTo(q.dx, q.dy);
  }
  shape.lineTo(apex.dx, apex.dy);
  for (final q in top.reversed) {
    shape.lineTo(q.dx, q.dy);
  }
  shape.close();
  final bounds = shape.getBounds().inflate(g.unit * 0.05);
  stage.add(
    BlendMode.multiply,
    bounds,
    (c) => c..drawPath(shape, g.blur(0.003)..color = Color.fromRGBO(38, 26, 22, 0.9 * p.amount)),
  );
}

/// 속눈썹: 뿌리는 굵고 끝은 뾰족한 털을 몇 올씩 뭉쳐 심는다. 눈머리는 거의 서 있고 눈꼬리로 갈수록 길고 바깥으로 눕는다.
/// 예전엔 같은 굵기 선을 고르게 세워 빗살처럼 보였다 (오너 2026-12-25).
/// 풍성하게 = 길고 촘촘하게, 아래까지 = 아래 눈꺼풀에도 짧고 성기게.
void _lashes(MakeupStage stage, _Geo g, MakeupStyle p, List<Offset> eye, Offset ec, double side) {
  final lid = _upperLid(g, eye, ec, side);
  // 위 눈꺼풀 점이 너무 적으면(윤곽이 덜 잡힌 눈) 선이 엉뚱한 데로 간다 — 그리지 않는다. ML Kit 은 눈 하나에 16점.
  if (lid.length < 5) return;
  final eyeW = (g.along(lid.last) - g.along(lid.first)).abs().clamp(g.unit * 0.2, g.unit);
  final volume = p.style == 'volume';
  final rnd = math.Random(side < 0 ? 11 : 13);
  final out = g.u * side;
  final path = Path();
  void clumps(List<Offset> line, int count, double length, double width, {bool lower = false}) {
    final metric = (Path()..addPolygon(line, false)).computeMetrics().firstOrNull;
    if (metric == null) return;
    final up = lower ? g.v : -g.v;
    for (var i = 0; i < count; i++) {
      final t = (0.1 + 0.88 * (i + 0.2 + 0.6 * rnd.nextDouble()) / count).clamp(0.0, 1.0);
      final at = metric.getTangentForOffset(metric.length * t)?.position;
      if (at == null) continue;
      // 눈머리 −15° → 눈꼬리 +58°.
      final turn = -0.26 + 1.28 * math.pow(t, 1.25) + 0.14 * (rnd.nextDouble() - 0.5);
      final dir = up * math.cos(turn) + out * math.sin(turn);
      final l = length * (0.42 + 0.58 * math.pow(t, 0.8)) * (0.78 + 0.4 * rnd.nextDouble());
      final tip = at + dir * l;
      final hairs = 1 + rnd.nextInt(lower ? 2 : 3);
      for (var k = 0; k < hairs; k++) {
        // 뿌리는 벌어지고 끝은 모인다.
        final spread = (k - (hairs - 1) / 2) * eyeW * 0.022;
        final root = at + out * spread;
        final end = tip + out * (spread * 0.3) - dir * (l * 0.22 * k * rnd.nextDouble());
        // 처음엔 바깥으로 눕다가 위로 말려 올라간다.
        final ctrl = root + dir * (l * 0.5) + out * (l * 0.13) - up * (l * 0.06);
        _hair(path, root, ctrl, end, width * (0.8 + 0.4 * rnd.nextDouble()));
      }
    }
  }

  clumps(lid, volume ? 17 : 12, eyeW * (volume ? 0.17 : 0.12), eyeW * (volume ? 0.013 : 0.01));
  if (p.style == 'lower') {
    clumps(_lowerLid(g, eye, ec, side), 9, eyeW * 0.06, eyeW * 0.007, lower: true);
  }
  final bounds = path.getBounds().inflate(g.unit * 0.05);
  const ink = Color(0xFF2A1D19);
  stage.add(
    BlendMode.multiply,
    bounds,
    (c) => c
      // 뿌리 쪽 옅은 그늘 — 털이 눈꺼풀에서 떠 보이지 않게.
      ..drawPath(
        Path()..addPolygon([
          for (final (i, q) in lid.indexed)
            if (i > 0) q,
        ], false),
        g.blur(0.006)
          ..style = PaintingStyle.stroke
          ..strokeWidth = eyeW * 0.02
          ..color = ink.withValues(alpha: 0.35 * p.amount),
      )
      ..drawPath(path, g.blur(0.0012)..color = ink.withValues(alpha: 0.85 * p.amount)),
  );
}

/// 글리터 메이크업: 고른 부위 안에 반짝이 알갱이를 뿌린다. 자리는 얼굴 축 기준 고정 난수라
/// 미리보기·저장(크기가 달라도)에서 같은 자리에 같은 알갱이. 스크린 섞기 + 큰 알갱이엔 십자 빛.
void _glitter(
  MakeupStage stage,
  _Space s,
  _Geo g,
  GlitterLook p,
  List<Offset> le,
  Offset lc,
  List<Offset> re,
  Offset rc,
) {
  final angle = math.atan2(g.u.dy, g.u.dx);
  final areas = <Path>[];
  Path oval(Offset c, double w, double h, double turn) =>
      (Path()..addOval(Rect.fromCenter(center: Offset.zero, width: w, height: h))).transform(
        _rotateAt(c, angle + turn),
      );
  switch (p.area) {
    case 'under_eye':
      for (final (side, c) in [(-1.0, lc), (1.0, rc)]) {
        areas.add(
          oval(
            c + g.v * (g.unit * 0.16) + g.u * (side * g.unit * 0.03),
            g.unit * 0.42,
            g.unit * 0.12,
            0,
          ),
        );
      }
    case 'cheek':
      for (final (side, c) in [(-1.0, lc), (1.0, rc)]) {
        areas.add(
          oval(
            c + g.v * (g.unit * 0.45) + g.u * (side * g.unit * 0.06),
            g.unit * 0.5,
            g.unit * 0.3,
            side * 0.25,
          ),
        );
      }
    case 'lip':
      final top = s.all(s.face.upperLip);
      final bottom = s.all(s.face.mouth);
      if (s.face.lipsCovered || top.length < 2 || bottom.length < 2) return;
      areas.add(_band(g, top, bottom));
    default:
      for (final (side, c) in [(-1.0, lc), (1.0, rc)]) {
        // 눈두덩: 눈 위 ~ 눈썹 아래 가운데. 뜬 눈은 뺀다 (눈알 위에 반짝이가 얹히지 않게 — 눈 확인 2026-12-24).
        final eye = side < 0 ? le : re;
        final lid = oval(
          c - g.v * (g.unit * 0.17) + g.u * (side * g.unit * 0.03),
          g.unit * 0.46,
          g.unit * 0.16,
          0,
        );
        areas.add(
          eye.length < 3
              ? lid
              : Path.combine(
                  PathOperation.difference,
                  lid,
                  _smoothClosed(_ordered(eye)).transform(_scaleAt(c, 1.3)),
                ),
        );
      }
  }
  final rnd = math.Random(7);
  final count = (18 + 70 * p.amount).round();
  final r0 = g.unit * (0.004 + 0.012 * p.size);
  final dots = Paint()..color = p.color.withValues(alpha: 0.75 * (0.5 + 0.5 * p.amount));
  final glints = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.5, r0 * 0.35)
    ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.7 * p.amount);
  var bounds = Rect.zero;
  for (final a in areas) {
    bounds = bounds == Rect.zero ? a.getBounds() : bounds.expandToInclude(a.getBounds());
  }
  stage.add(BlendMode.screen, bounds.inflate(g.unit * 0.05), (c) {
    for (final a in areas) {
      final b = a.getBounds();
      c
        ..save()
        ..clipPath(a);
      for (var i = 0; i < count; i++) {
        final q = Offset(b.left + rnd.nextDouble() * b.width, b.top + rnd.nextDouble() * b.height);
        final r = r0 * (0.5 + rnd.nextDouble());
        c.drawCircle(q, r, dots);
        if (rnd.nextDouble() < 0.18) {
          final l = r * 3.2;
          c
            ..drawLine(q - Offset(l, 0), q + Offset(l, 0), glints)
            ..drawLine(q - Offset(0, l), q + Offset(0, l), glints);
        }
      }
      c.restore();
    }
  });
}
