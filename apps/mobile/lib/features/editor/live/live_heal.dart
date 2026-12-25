import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_color.dart' show skinColorWeight;
import 'package:beautychange/features/editor/live/live_red.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable, listEquals;
import 'package:material_ui/material_ui.dart';

/// 잡티 지우기 (skin.blemish.auto · skin.blemish.manual, 렌더 단계 ① restore).
///
/// - 찾기: 얼굴 안에서 주변 피부보다 조금 진하거나 붉은 작은 둥근 점만 고른다 ([blemishesIn]).
///   눈·눈썹·입술·콧구멍 둘레와 머리카락 같은 가는 선은 빼고, 아주 진한 큰 점(점·애교점)은 남긴다 —
///   얼굴 특징을 지우지 않는다 (설계서 0장 '얼굴을 평가하지 않는다', RETOUCH_MAKEUP_PLAN 잡티 항목).
/// - 지우기: 점 둘레 네 방향의 맨 피부를 가져와 평균 내 부드러운 원으로 덮는다 ([paintHealed]).
///   흐림이 아니라 옆 피부를 옮겨 오는 것이라 결이 남는다 (콘텐츠 인식 채우기의 가장 단순한 꼴 —
///   OpenCV inpaint·Photoshop 스팟 힐링과 같은 생각: 둘레에서 채운다).
/// - 순서: 원본에서 지운 뒤 필터·얼굴형·톤을 그 위에 (미리보기·저장 같은 순서, ADR 0035 보탬 2).

/// 지울 자리 하나 (원본 0~1, r = 짧은 변 비율, dirs = 피부 가져올 방향 비트 — Blemish.dirs, 0 = 네 대각선).
typedef HealSpot = ({double x, double y, double r, int dirs});

/// 잡티 지우기 값. [auto] 0~1 = 자동 세기, [manual] = 붓으로 누른 자리.
@immutable
class Heal {
  const new({
    this.auto = 0,
    this.manual = const [],
    this.wrinkle = 0,
    this.red = 0,
    this.own = const Own<FaceHeal>(),
  });

  static const none = Heal();

  final double auto;
  final List<HealSpot> manual;

  /// 주름 완화 세기 0~1 (skin.wrinkle) — 눈 밑·눈꼬리·팔자 자리만 부드럽게, 원본 단계에서.
  final double wrinkle;

  /// 붉은기 줄이기 세기 0~1 (skin.redness, live_red.dart).
  final double red;

  /// 얼굴마다 따로 정한 세기 (ADR 0037).
  final Own<FaceHeal> own;

  FaceHeal _of(FaceGeometry f) => own.of(f, (auto: auto, wrinkle: wrinkle, red: red));

  bool get isEmpty => auto <= 0 && manual.isEmpty && wrinkle <= 0 && red <= 0 && own.isEmpty;

  /// 이 얼굴들에서 원본에 할 일 (잡티 자리 + 주름 완화).
  RestoreJob jobFor(List<FaceGeometry> faces) => RestoreJob(
    spots: spotsFor(faces),
    wrinkles: [
      for (final f in faces)
        if (f.usable && _of(f).wrinkle > 0) (face: f, amount: _of(f).wrinkle),
    ],
    calm: [
      for (final f in faces)
        if (f.red case final map? when _of(f).red > 0) (map: map, amount: _of(f).red),
    ],
  );

  /// 실제로 지울 자리: 자동(세기만큼 또렷한 잡티부터) + 붓.
  List<HealSpot> spotsFor(List<FaceGeometry> faces) {
    if (isEmpty) return const [];
    final out = <HealSpot>[];
    for (final f in faces) {
      final amount = _of(f).auto;
      if (amount <= 0) continue;
      final cut = blemishThreshold(amount);
      for (final b in f.blemishes) {
        if (b.score >= cut) out.add((x: b.x, y: b.y, r: b.r, dirs: b.dirs));
      }
    }
    return out..addAll(manual);
  }

  @override
  bool operator ==(Object other) =>
      other is Heal &&
      other.auto == auto &&
      other.wrinkle == wrinkle &&
      other.red == red &&
      other.own == own &&
      listEquals(other.manual, manual);

  @override
  int get hashCode => Object.hash(auto, wrinkle, red, own, Object.hashAll(manual));
}

/// 얼굴 하나의 원본 단계 세기 (잡티 자동·주름 완화·붉은기, 0~1).
typedef FaceHeal = ({double auto, double wrinkle, double red});

/// 원본 단계에서 할 일 하나: 지울 잡티 자리, 주름 완화와 붉은기(얼굴마다 세기).
@immutable
class RestoreJob {
  const new({this.spots = const [], this.wrinkles = const [], this.calm = const []});

  final List<HealSpot> spots;
  final List<({FaceGeometry face, double amount})> wrinkles;
  final List<({RedMap map, double amount})> calm;

  bool get isEmpty => spots.isEmpty && wrinkles.isEmpty && calm.isEmpty;

  @override
  bool operator ==(Object other) =>
      other is RestoreJob &&
      listEquals(other.wrinkles, wrinkles) &&
      listEquals(other.spots, spots) &&
      listEquals(other.calm, calm);

  @override
  int get hashCode =>
      Object.hash(Object.hashAll(wrinkles), Object.hashAll(spots), Object.hashAll(calm));
}

/// 자동 세기 → 고를 잡티의 최소 또렷함. 세기를 올리면 옅은 잡티까지 지운다.
double blemishThreshold(double amount) => _lerp(0.11, 0.03, amount.clamp(0.0, 1.0));

/// 붓 반지름 값(tools.yaml radius 4~64) → 짧은 변 비율. 1000 픽셀 짧은 변 사진에서 그 픽셀 수.
double manualRadius(Object? v) => (((v as num?) ?? 16).clamp(4, 64)) / 1000;

/// 원탭 보정(beauty.auto) 묶음: 세기 1 일 때 각 피부 값. 세기만큼 곱한다 (부위 도구를 따로 쓰면 그 값이 이긴다).
/// 얼굴을 본 결과도 쓴다 — 잡티는 찾은 자리만, 치아는 이가 보일 때만 칠해진다.
const ({
  double smooth,
  double texture,
  double brightness,
  double shine,
  double detail,
  double blemish,
  double darkCircle,
  double teeth,
})
beautyAuto = (
  smooth: 0.6,
  texture: 0.45,
  brightness: 0.3,
  shine: 0.4,
  detail: 0.2,
  blemish: 0.7,
  darkCircle: 0.5,
  teeth: 0.35,
);

/// 계획에서 잡티 값만. 붓 자리는 op 마다 쌓인다 (tools.yaml accumulate).
Heal healOf(RenderPlan plan) {
  final all = _healSteps(plan.stepsFor(null));
  FaceHeal strength(Heal h) => (auto: h.auto, wrinkle: h.wrinkle, red: h.red);
  return Heal(
    auto: all.auto,
    manual: all.manual,
    wrinkle: all.wrinkle,
    red: all.red,
    own: Own.read(plan, strength(all), (id) => strength(_healSteps(plan.stepsFor(id)))),
  );
}

Heal _healSteps(Iterable<RenderStep> steps) {
  var auto = 0.0;
  var wrinkle = 0.0;
  var red = 0.0;
  // 잡티 자동을 직접 정했으면 원탭 보정보다 그 값 (단계 순서상 잡티(①)가 원탭(⑤)보다 먼저 읽힌다).
  var explicit = false;
  final manual = <HealSpot>[];
  for (final s in steps) {
    switch (s.tool.id) {
      case 'beauty.auto' when !explicit:
        auto = (((s.params['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0) * beautyAuto.blemish;
      case 'skin.blemish.auto':
        explicit = true;
        auto = (((s.params['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
      case 'skin.wrinkle':
        wrinkle = (((s.params['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
      case rednessTool:
        red = (((s.params['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
      case 'skin.blemish.manual':
        final r = manualRadius(s.params['radius']);
        manual.addAll(healSpotsOf(s.params['spots'], r));
    }
  }
  return Heal(auto: auto, manual: List.unmodifiable(manual), wrinkle: wrinkle, red: red);
}

/// 붓 자리 저장 값 `[[x, y], …]` (0~1) → 자리. 틀린 값·그림 밖은 버린다, 한 op 최대 [maxManualSpots].
List<HealSpot> healSpotsOf(Object? v, double r) {
  if (v is! List) return const [];
  final out = <HealSpot>[];
  for (final p in v) {
    if (out.length >= maxManualSpots) break;
    if (p is! List || p.length < 2) continue;
    final x = p[0];
    final y = p[1];
    if (x is! num || y is! num) continue;
    if (x < 0 || x > 1 || y < 0 || y > 1) continue;
    out.add((x: x.toDouble(), y: y.toDouble(), r: r, dirs: 0));
  }
  return out;
}

/// 붓 op 하나에 담는 자리 상한 (저장 크기·그리기 시간).
const maxManualSpots = 200;

/// 붓 자리 하나를 저장 값으로 (소수 넷째 자리).
List<double> healSpotValue(double x, double y) => [
  (x.clamp(0.0, 1.0) * 10000).round() / 10000,
  (y.clamp(0.0, 1.0) * 10000).round() / 10000,
];

/// [image] 에 원본 단계 일([job])을 한 새 그림 (미리보기 — 그래픽 칩에서 바로). 할 게 없으면 [image] 그대로.
ui.Image healImageSync(ui.Image image, RestoreJob job) {
  if (job.isEmpty) return image;
  final rec = ui.PictureRecorder();
  paintRestored(Canvas(rec), image, job);
  final pic = rec.endRecording();
  final out = pic.toImageSync(image.width, image.height);
  pic.dispose();
  return out;
}

/// 저장용: 다 그려질 때까지 기다린다.
Future<ui.Image> healImage(ui.Image image, RestoreJob job) async {
  if (job.isEmpty) return image;
  final rec = ui.PictureRecorder();
  paintRestored(Canvas(rec), image, job);
  final pic = rec.endRecording();
  final out = await pic.toImage(image.width, image.height);
  pic.dispose();
  return out;
}

/// 원본 단계: 잡티를 둘레 피부로 덮고 → 주름 자리를 부드럽게 → 붉은 데를 자기 피부색으로.
void paintRestored(Canvas canvas, ui.Image image, RestoreJob job) {
  paintHealed(canvas, image, job.spots);
  for (final w in job.wrinkles) {
    if (w.face.usable && w.amount > 0) _wrinkles(canvas, image, w.face, w.amount);
  }
  for (final c in job.calm) {
    paintCalm(canvas, Size(image.width.toDouble(), image.height.toDouble()), c.map, c.amount);
  }
}

/// 주름 완화 자리 ([w]×[h] 픽셀): 눈 밑·눈꼬리·팔자 모양과 다시 뺄 눈 모양, 얼굴 폭.
/// 주름 완화: 얼굴 점으로 눈 밑·눈꼬리·팔자(코 옆 → 입꼬리) 자리를 잡아, 그 자리만 흐린 그림을 부드러운 경계로 섞는다.
/// 눈 자체(속눈썹·눈동자)는 다시 빼서 그대로 둔다. 이마는 앞머리가 덮는 일이 많아 넣지 않는다(흐리면 머리카락이 번진다).
/// 흐림은 얼굴 폭의 1.6% — 가는 주름 선은 사라지고 볼의 큰 그늘(입체)은 남는 크기.
({Path zones, Path eyes, double faceW}) wrinkleZones(FaceGeometry f, double w, double h) {
  Offset px(Offset p) => Offset(p.dx * w, p.dy * h);
  Rect boxOf(List<Offset> ps) {
    var l = double.infinity;
    var t = double.infinity;
    var r = -double.infinity;
    var b = -double.infinity;
    for (final p in ps) {
      final q = px(p);
      l = math.min(l, q.dx);
      r = math.max(r, q.dx);
      t = math.min(t, q.dy);
      b = math.max(b, q.dy);
    }
    return Rect.fromLTRB(l, t, r, b);
  }

  final face = boxOf(f.oval);
  final fw = face.width;
  final mid = face.center.dx;
  final zones = Path();
  final eyes = Path();
  for (final eye in [f.leftEye, f.rightEye]) {
    final e = boxOf(eye);
    final ew = math.max(e.width, fw * 0.08);
    final eh = math.max(e.height, ew * 0.3);
    final side = e.center.dx < mid ? -1.0 : 1.0;
    // 눈 밑: 아래 눈꺼풀 바로 아래 반달.
    zones.addOval(
      Rect.fromCenter(
        center: Offset(e.center.dx, e.bottom + eh * 1.2),
        width: ew * 1.25,
        height: eh * 2.4,
      ),
    );
    // 눈꼬리: 바깥 눈가.
    final corner = Offset(side < 0 ? e.left : e.right, e.center.dy);
    zones.addOval(
      Rect.fromCenter(
        center: corner + Offset(side * ew * 0.32, eh * 0.15),
        width: ew * 0.6,
        height: eh * 2.4,
      ),
    );
    eyes.addOval(e.inflate(eh * 0.25));
  }
  // 팔자: 콧볼 옆 → 입꼬리 바깥.
  final nose = f.noseBottom;
  final lips = [...f.upperLip, ...f.mouth];
  if (nose.length >= 2 && lips.length >= 2) {
    final nb = boxOf(nose);
    final lb = boxOf(lips);
    for (final side in const [-1.0, 1.0]) {
      final from =
          Offset(side < 0 ? nb.left : nb.right, nb.center.dy) + Offset(side * fw * 0.025, 0);
      final to = Offset(side < 0 ? lb.left : lb.right, lb.center.dy) + Offset(side * fw * 0.04, 0);
      final along = to - from;
      final n = Offset(-along.dy, along.dx) / math.max(along.distance, 1) * (fw * 0.05);
      // 선 양 끝이 남지 않게 앞뒤로 조금 더 늘린다.
      final a = from - along * 0.15;
      final b = to + along * 0.15;
      zones.addPolygon([a + n, b + n * 0.8, b - n * 0.8, a - n], true);
    }
  }
  return (zones: zones, eyes: eyes, faceW: fw);
}

void _wrinkles(Canvas canvas, ui.Image image, FaceGeometry f, double amount) {
  final (:zones, :eyes, faceW: fw) = wrinkleZones(
    f,
    image.width.toDouble(),
    image.height.toDouble(),
  );
  final sigma = math.max(1, fw * 0.016).toDouble();
  final bounds = zones.getBounds().inflate(sigma * 4);
  final alpha = (amount * wrinkleStrength).clamp(0.0, 1.0);
  canvas
    // 층 전체 세기 = 주름 완화 세기.
    ..saveLayer(bounds, Paint()..color = Color.fromRGBO(0, 0, 0, alpha))
    // ① 자리 모양 (경계를 넓게 번지게) ② 눈은 뺀다 ③ 그 안에만 흐린 그림.
    ..drawPath(
      zones,
      Paint()
        ..color = const Color(0xFFFFFFFF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, fw * 0.012),
    )
    ..drawPath(
      eyes,
      Paint()
        ..blendMode = BlendMode.dstOut
        ..color = const Color(0xFFFFFFFF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, fw * 0.006),
    )
    ..drawImage(
      image,
      Offset.zero,
      Paint()
        ..blendMode = BlendMode.srcIn
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
    )
    ..restore();
}

/// 주름 완화 1 일 때 흐린 그림을 섞는 비율 (1 이면 결까지 다 사라져 플라스틱 — 결이 조금 남게).
const wrinkleStrength = 0.85;

/// 원을 채울 피부를 가져오는 거리 (반지름 배). 잡티 가장자리 번짐을 넘어 맨 피부에 닿게.
const healReach = 2.1;

/// 네 대각선 (방향 비트 1·3·5·7).
const healDiagonals = 0xAA;

/// [image] 를 원래 크기로 그리고 [spots] 자리를 둘레 피부로 덮는다.
void paintHealed(Canvas canvas, ui.Image image, List<HealSpot> spots) {
  canvas.drawImage(image, Offset.zero, Paint());
  final short = math.min(image.width, image.height).toDouble();
  for (final s in spots) {
    final c = Offset(s.x * image.width, s.y * image.height);
    final r = math.max(1.5, s.r * short);
    final box = Rect.fromCircle(center: c, radius: r);
    canvas
      ..save()
      ..clipRect(box)
      ..saveLayer(box, Paint());
    // 고른 방향(없으면 네 대각선)의 피부를 같은 비율로 평균 (1, 1/2, 1/3 … 로 차례로 덮으면 고르게 섞인다).
    final dirs = s.dirs == 0 ? healDiagonals : s.dirs;
    var i = 0;
    for (var b = 0; b < 8; b++) {
      if (dirs & (1 << b) == 0) continue;
      final a = b * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a)) * (r * healReach);
      canvas.drawImage(image, -d, Paint()..color = Color.fromRGBO(0, 0, 0, 1 / (i + 1)));
      i++;
    }
    // 원 밖(상자 모서리)까지 덮어야 네모 자국이 안 남는다 — 상자 전체를 둥근 번짐으로 깎는다.
    canvas
      ..drawRect(
        box,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.radial(
            c,
            r,
            const [Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0x00FFFFFF)],
            const [0, 0.5, 1],
          ),
      )
      ..restore()
      ..restore();
  }
}

/// 얼굴 하나에서 잡티 자리를 찾는다 ([rgba] = [w]×[h] 바로 세운 그림, 얼굴 찾을 때 한 번).
///
/// 얼굴 상자를 긴 변 [blemishGrid] 칸으로 줄여 밝기·붉기를 재고, 주변 평균(얼굴 폭 4.5%)보다 진하거나 붉은 곳의
/// 꼭대기를 고른다. 둥근지(여덟 방향 다 옅어지는지) 보고 머리카락·주름 선을 뺀다. 최대 [maxBlemishes] 개.
List<Blemish> blemishesIn(Uint8List rgba, int w, int h, FaceGeometry f) {
  if (!f.usable || w <= 0 || h <= 0) return const [];
  final oval = _ordered(f.oval);
  var l = 1.0;
  var t = 1.0;
  var r = 0.0;
  var b = 0.0;
  for (final p in oval) {
    l = math.min(l, p.dx);
    r = math.max(r, p.dx);
    t = math.min(t, p.dy);
    b = math.max(b, p.dy);
  }
  final x0 = (l * w).floor().clamp(0, w - 1);
  final y0 = (t * h).floor().clamp(0, h - 1);
  final x1 = (r * w).ceil().clamp(x0 + 1, w);
  final y1 = (b * h).ceil().clamp(y0 + 1, h);
  final bw = x1 - x0;
  final bh = y1 - y0;
  // 얼굴이 너무 작으면 잡티를 가려낼 수 없다.
  if (bw < 60 || bh < 60) return const [];
  final k = math.max(1, (math.max(bw, bh) / blemishGrid).ceil());
  final gw = bw ~/ k;
  final gh = bh ~/ k;
  if (gw < 16 || gh < 16) return const [];
  final n = gw * gh;
  final lum = Float64List(n);
  final red = Float64List(n);
  final cr = Float64List(n);
  final cg = Float64List(n);
  final cb = Float64List(n);
  for (var gy = 0; gy < gh; gy++) {
    for (var gx = 0; gx < gw; gx++) {
      var sr = 0.0;
      var sg = 0.0;
      var sb = 0.0;
      for (var dy = 0; dy < k; dy++) {
        final row = (y0 + gy * k + dy) * w;
        for (var dx = 0; dx < k; dx++) {
          final i = (row + x0 + gx * k + dx) * 4;
          sr += rgba[i];
          sg += rgba[i + 1];
          sb += rgba[i + 2];
        }
      }
      final m = 255.0 * k * k;
      final j = gy * gw + gx;
      cr[j] = sr / m;
      cg[j] = sg / m;
      cb[j] = sb / m;
      lum[j] = 0.2126 * cr[j] + 0.7152 * cg[j] + 0.0722 * cb[j];
      red[j] = (cr[j] - cg[j]) / (cr[j] + cg[j] + cb[j] + 1e-3);
    }
  }
  // 작은 흐림(3×3, 잡음 줄이기)과 주변 평균(얼굴 폭 4.5%).
  final big = math.max(3, (gw * 0.045).round());
  final lum1 = _boxMean(lum, gw, gh, 1);
  final red1 = _boxMean(red, gw, gh, 1);
  final lumM = _boxMean(lum, gw, gh, big);
  final redM = _boxMean(red, gw, gh, big);
  final mr = _boxMean(cr, gw, gh, big);
  final mg = _boxMean(cg, gw, gh, big);
  final mb = _boxMean(cb, gw, gh, big);
  final cr1 = _boxMean(cr, gw, gh, 1);
  final cg1 = _boxMean(cg, gw, gh, 1);
  final cb1 = _boxMean(cb, gw, gh, 1);
  // 뺄 자리: 눈·눈썹·입술·콧구멍 둘레 (상자 기준 0~1).
  final keepOut = _keepOut(f);
  final center = FaceGeometry.meanOf(oval);
  final inner = [for (final p in oval) center + (p - center) * 0.9];
  final score = Float64List(n);
  final dark = Float64List(n);
  for (var gy = 0; gy < gh; gy++) {
    for (var gx = 0; gx < gw; gx++) {
      final j = gy * gw + gx;
      final p = Offset((x0 + (gx + 0.5) * k) / w, (y0 + (gy + 0.5) * k) / h);
      if (!_inside(p, inner) || keepOut.any((e) => e.contains(p))) continue;
      if (!_skinLike(mr[j], mg[j], mb[j])) continue;
      final d = lumM[j] - lum1[j];
      final rr = red1[j] - redM[j];
      dark[j] = d;
      // 어두움은 둘레 밝기에 비례해서 (그늘진 얼굴도 같은 기준 — 0.7 = 보통 피부 밝기), 붉은 기는 이미 비율이다.
      score[j] = math.max(0, d) / math.max(lumM[j], 0.15) * 0.7 + 0.6 * math.max(0, rr);
    }
  }

  // 얼굴 피부 밝기 가운데값 — 둘레가 이보다 확 어두우면 머리카락·그늘로 본다.
  final skinLums = <double>[
    for (var j = 0; j < n; j++)
      if (score[j] > 0 || dark[j] != 0) lumM[j],
  ]..sort();
  final medL = skinLums.isEmpty ? 0.5 : skinLums[skinLums.length ~/ 2];
  final found = <({int gx, int gy, double s, double rad, int dirs})>[];
  const minScore = 0.025;
  for (var gy = 2; gy < gh - 2; gy++) {
    for (var gx = 2; gx < gw - 2; gx++) {
      final s = score[gy * gw + gx];
      if (s < minScore) continue;
      var top = true;
      for (var dy = -2; dy <= 2 && top; dy++) {
        for (var dx = -2; dx <= 2; dx++) {
          if ((dx != 0 || dy != 0) && score[(gy + dy) * gw + gx + dx] > s) {
            top = false;
            break;
          }
        }
      }
      if (!top) continue;
      // 반지름: 네 방향으로 반 아래로 떨어질 때까지.
      var sum = 0.0;
      for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
        var step = 1;
        while (step < big) {
          final x = gx + dx * step;
          final y = gy + dy * step;
          if (x < 0 || y < 0 || x >= gw || y >= gh || score[y * gw + x] < s * 0.5) break;
          step++;
        }
        sum += step;
      }
      final rad = (sum / 4).clamp(1.0, big * 0.7);
      final j0 = gy * gw + gx;
      // 붉은 기보다 어두움이 앞서는 점은 점(애교점)·주근깨·머리카락·속눈썹으로 보고 남긴다 —
      // 여드름·뾰루지는 붉은 기가 먼저고 조금만 진하다. 둘레보다 확 진한 것도 남긴다.
      // 빠진 색: 붉은 잡티는 초록이 빨강보다 훨씬 많이 빠지고(붉어진다), 점·주근깨는 고르게 빠진다(갈색).
      final dR = mr[j0] - cr1[j0];
      final dG = mg[j0] - cg1[j0];
      if (dark[j0] > lumM[j0] * moleDarkness ||
          (dark[j0] > 0.03 && dG < math.max(dR, 0.004) * moleRedRatio)) {
        continue;
      }
      // 둥근가: 열여섯 방향 반지름 두 배 자리에서 옅어져야 한다. 옆 잡티 하나(이웃한 두세 방향)는 봐주되,
      // 마주 보는 두 방향이 다 진하면 선(머리카락·주름·손가락 틈)이다. 둘레 피부도 고르게
      // (위·아래 세 칸씩 빼고 잰 밝기·붉기 폭 — 손·머리 경계는 한쪽이 진하고 한쪽이 밝다).
      final ringLum = <double>[];
      final ringRed = <double>[];
      final over = <int>[];
      var inside = true;
      var bare = 0;
      for (var a = 0; a < 16; a++) {
        final ang = a * math.pi / 8;
        final x = (gx + math.cos(ang) * (rad * 2.2 + 1)).round();
        final y = (gy + math.sin(ang) * (rad * 2.2 + 1)).round();
        if (x < 0 || y < 0 || x >= gw || y >= gh) {
          inside = false;
          break;
        }
        final q = y * gw + x;
        if (score[q] > s * 0.45) over.add(a);
        if (!_skinLike(cr1[q], cg1[q], cb1[q]) || lum1[q] < medL * 0.72) bare++;
        ringLum.add(lum1[q]);
        ringRed.add(red1[q]);
      }
      // 둘레가 피부가 아니면(머리카락 끝·눈썹 꼬리·그늘진 경계) 고르지 않는다.
      if (!inside || bare > 2) {
        continue;
      }
      // 진한 쪽이 두 배 멀리서도 진하면 옆 잡티가 아니라 이어지는 선(끝)이다.
      bool goesOn(int a) {
        final ang = a * math.pi / 8;
        final x = (gx + math.cos(ang) * (rad * 4.4 + 2)).round();
        final y = (gy + math.sin(ang) * (rad * 4.4 + 2)).round();
        if (x < 0 || y < 0 || x >= gw || y >= gh) return false;
        return score[y * gw + x] > s * 0.45;
      }

      final line =
          over.length > 4 ||
          over.any((a) => over.any((b) => ((a - b).abs() % 16 - 8).abs() <= 2)) ||
          over.any(goesOn);
      if (line) {
        continue;
      }
      // 빛이 한쪽에서 들어 둘레가 고르게 밝아지는 것(기울기)은 빼고 잰다 — 옆에서 빛 받은 얼굴도 잡티를 찾게.
      // 기울기 = 둘레 값에 맞춘 cos·sin 한 바퀴. 손·머리 경계(계단)는 이걸로 안 지워져 남는다.
      _detrend(ringLum);
      _detrend(ringRed);
      ringLum.sort();
      ringRed.sort();
      final double d0 = math.max(0, dark[j0]);
      final double r0 = math.max(0, red1[j0] - redM[j0]);
      if (ringLum[12] - ringLum[3] > math.max(0.05, d0 * 1.6) ||
          ringRed[12] - ringRed[3] > math.max(0.04, r0 * 1.6)) {
        continue;
      }
      // 덮을 피부를 가져올 방향: 지울 때와 같은 거리에서 맨 피부이고 둘레 밝기와 가까운 쪽 넷까지.
      // 둘이 안 되면(얼굴 끝·머리카락 옆) 지우면 얼룩이 남으니 고르지 않는다.
      final reach = (rad + 0.8) * 1.4 * healReach;
      final picks = <(int, double)>[];
      for (var b = 0; b < 8; b++) {
        final a = b * math.pi / 4;
        final x = (gx + math.cos(a) * reach).round();
        final y = (gy + math.sin(a) * reach).round();
        if (x < 0 || y < 0 || x >= gw || y >= gh) continue;
        final q = y * gw + x;
        final p = Offset((x0 + (x + 0.5) * k) / w, (y0 + (y + 0.5) * k) / h);
        if (!_inside(p, oval) || !_skinLike(cr1[q], cg1[q], cb1[q]) || score[q] > s * 0.45) {
          continue;
        }
        final diff = (lum1[q] - lumM[j0]).abs() / lumM[j0] + (red1[q] - redM[j0]).abs();
        if (diff < 0.12) picks.add((b, diff));
      }
      if (picks.length < 2) {
        continue;
      }
      picks.sort((a, b) => a.$2.compareTo(b.$2));
      var dirs = 0;
      for (final p in picks.take(4)) {
        dirs |= 1 << p.$1;
      }
      found.add((gx: gx, gy: gy, s: s, rad: rad, dirs: dirs));
    }
  }
  found.sort((a, b) => b.s.compareTo(a.s));
  final kept = <({int gx, int gy, double s, double rad, int dirs})>[];
  for (final c in found) {
    if (kept.length >= maxBlemishes) break;
    final near = kept.any((o) {
      final dx = (o.gx - c.gx).toDouble();
      final dy = (o.gy - c.gy).toDouble();
      return math.sqrt(dx * dx + dy * dy) < (o.rad + c.rad) * 1.2;
    });
    if (!near) kept.add(c);
  }
  final short = math.min(w, h).toDouble();
  return [
    for (final c in kept)
      Blemish(
        (x0 + (c.gx + 0.5) * k) / w,
        (y0 + (c.gy + 0.5) * k) / h,
        // 번진 가장자리까지 덮게 조금 크게.
        (c.rad + 0.8) * k * 1.4 / short,
        c.s.clamp(0.0, 1.0),
        dirs: c.dirs,
      ),
  ];
}

/// 잡티를 찾을 얼굴 상자 칸 수 (긴 변). 1280 사진의 얼굴(~500 픽셀)이면 두 픽셀에 한 칸.
const blemishGrid = 260;

/// 한 얼굴에서 고를 잡티 상한.
const maxBlemishes = 60;

/// 둘레 밝기의 이 비율보다 더 어두우면 점·머리카락으로 보고 남긴다.
const moleDarkness = 0.28;

/// 초록이 빠진 양이 빨강이 빠진 양의 이 배보다 작으면(고르게 어두워지면 = 갈색) 점·주근깨로 본다.
/// 맨 피부 → 여드름 자국은 1.7~3배, 갈색 점·주근깨는 0.9~1.3배 (색 계산 예, 설계 문서 잡티 항목).
const moleRedRatio = 1.45;

/// 얼굴 부위 둘레 (잡티로 고르지 않을 곳). 부위 상자를 조금 넓힌다.
List<Rect> _keepOut(FaceGeometry f) {
  Rect? boxOf(List<Offset> ps, double grow) {
    if (ps.isEmpty) return null;
    var l = ps.first.dx;
    var t = ps.first.dy;
    var r = l;
    var b = t;
    for (final p in ps) {
      l = math.min(l, p.dx);
      r = math.max(r, p.dx);
      t = math.min(t, p.dy);
      b = math.max(b, p.dy);
    }
    final rect = Rect.fromLTRB(l, t, r, b);
    final pad = math.max(rect.width, rect.height) * grow;
    return rect.inflate(pad);
  }

  final faceW = () {
    var l = 1.0;
    var r = 0.0;
    for (final p in f.oval) {
      l = math.min(l, p.dx);
      r = math.max(r, p.dx);
    }
    return r - l;
  }();
  return [
    ?boxOf(f.leftEye, 0.35),
    ?boxOf(f.rightEye, 0.35),
    ?boxOf([...f.leftBrow, ...f.leftBrowBottom], 0.15),
    ?boxOf([...f.rightBrow, ...f.rightBrowBottom], 0.15),
    ?boxOf([...f.upperLip, ...f.mouth], 0.12),
    if (f.noseBottom.isNotEmpty) boxOf(f.noseBottom, 0)!.inflate(faceW * 0.04),
  ];
}

/// 둘레 16칸 값에서 한 바퀴 기울기(평균 + cos·sin)를 뺀다.
void _detrend(List<double> v) {
  final n = v.length;
  var a = 0.0;
  var c = 0.0;
  var s = 0.0;
  for (var i = 0; i < n; i++) {
    final ang = i * 2 * math.pi / n;
    a += v[i];
    c += v[i] * math.cos(ang);
    s += v[i] * math.sin(ang);
  }
  a /= n;
  c *= 2 / n;
  s *= 2 / n;
  for (var i = 0; i < n; i++) {
    final ang = i * 2 * math.pi / n;
    v[i] -= a + c * math.cos(ang) + s * math.sin(ang);
  }
}

/// 칸 평균 (가로·세로 따로, 누적합). 가장자리는 있는 칸만.
Float64List _boxMean(Float64List v, int w, int h, int rad) {
  final tmp = Float64List(w * h);
  final out = Float64List(w * h);
  final acc = Float64List(math.max(w, h) + 1);
  for (var y = 0; y < h; y++) {
    acc[0] = 0;
    for (var x = 0; x < w; x++) {
      acc[x + 1] = acc[x] + v[y * w + x];
    }
    for (var x = 0; x < w; x++) {
      final a = math.max(0, x - rad);
      final b = math.min(w, x + rad + 1);
      tmp[y * w + x] = (acc[b] - acc[a]) / (b - a);
    }
  }
  for (var x = 0; x < w; x++) {
    acc[0] = 0;
    for (var y = 0; y < h; y++) {
      acc[y + 1] = acc[y] + tmp[y * w + x];
    }
    for (var y = 0; y < h; y++) {
      final a = math.max(0, y - rad);
      final b = math.min(h, y + rad + 1);
      out[y * w + x] = (acc[b] - acc[a]) / (b - a);
    }
  }
  return out;
}

List<Offset> _ordered(List<Offset> ps) {
  if (ps.length < 3) return ps;
  final c = FaceGeometry.meanOf(ps);
  return [...ps]..sort(
    (a, b) => math.atan2(a.dy - c.dy, a.dx - c.dx).compareTo(math.atan2(b.dy - c.dy, b.dx - c.dx)),
  );
}

/// 피부처럼 보이는 색인가 (주변 평균 색으로). 붉은 기 도는 분홍부터 노란 기 도는 피부까지 넓게 —
/// 필터 피부 보호([skinColorWeight])보다 넓다: 여기선 얼굴 윤곽 안에서 머리카락·배경·옷만 빼면 된다.
bool _skinLike(double r, double g, double b) {
  final mx = math.max(r, math.max(g, b));
  final mn = math.min(r, math.min(g, b));
  if (mx < 0.2 || mx != r) return false;
  final s = (mx - mn) / mx;
  if (s < 0.06 || s > 0.75) return false;
  // 빨강이 가장 크고, 초록이 파랑보다 너무 작지 않다 (자주색 배경 빼기). 색상 약 -25°~50°.
  final hue = 60 * (g - b) / (mx - mn);
  return hue > -25 && hue < 50;
}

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

double _lerp(double a, double b, double t) => a + (b - a) * t;
