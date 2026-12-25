import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

/// 필터 뒤 효과 단계 (실시간 렌더러, ADR 0016): 살짝 흐리게 → 플래시 → 빛번짐 → 뽀샤시 → 빛 샘 → 비네트 → 그레인 → 먼지 → 반짝이.
///
/// 필터마다 정해 둔 기본 효과(ssot/filters.yaml `effects`)와 효과 도구(effect.grain·vignette·sparkle·film)를
/// 미리보기·저장이 같은 식으로 그린다. 반짝이 자리는 사진에서 한 번 찾아 두고(밝은 곳·얼굴 둘레·눈가),
/// 막대는 몇 개를 그릴지·얼마나 진하게만 바꾼다 — 막대를 움직여도 반짝이가 튀어 다니지 않는다.
///
/// '티 안 나게'(조사 docs/research/natural_filter_apply_2026-12-21.md 4.10): 그레인은 중간 밝기에 가장 많이
/// (overlay 섞기), 크기는 긴 변 비율, 비네트는 가장자리만 부드럽게, 빛번짐은 아주 밝은 곳 둘레에만 빨강~주황.
/// 빛 샘·먼지는 필름 위의 것이라 사진이 아니라 결과 칸 기준 자리에 그린다 (ADR 0032).
typedef Effects = ({
  double grain,
  double grainSize,
  double grainColor,
  double vignette,
  double halation,
  double sparkle,
  double sparkleSize,
  String sparkleStyle,
  String sparkleSource,
  String leak,
  double dust,
  double bloom,
  double bloomSize,
  double flash,
  double soft,
  double softSize,
});

const Effects noEffects = (
  grain: 0,
  grainSize: 0.3,
  grainColor: 0,
  vignette: 0,
  halation: 0,
  sparkle: 0,
  sparkleSize: 0.4,
  sparkleStyle: 'star',
  sparkleSource: 'highlights',
  leak: 'none',
  dust: 0,
  bloom: 0,
  bloomSize: 0.5,
  flash: 0,
  soft: 0,
  softSize: 0.3,
);

bool hasEffects(Effects e) =>
    e.grain > 0 ||
    e.vignette != 0 ||
    e.halation > 0 ||
    e.sparkle > 0 ||
    leakLooks.containsKey(e.leak) ||
    e.bloom > 0 ||
    e.flash > 0 ||
    e.soft > 0 ||
    e.dust > 0;

/// 빛 샘 모양 하나: 결과 칸 가장자리 바깥쪽 두 곳에서 번지는 빛. 자리는 칸 0~1 (밖으로 나가도 된다),
/// 반지름은 긴 변 비율, `core` 는 빛 가운데 색, `rim` 은 번지는 끝 색.
typedef LeakLook = ({Offset a, double ra, Offset b, double rb, Color core, Color rim});

/// 빛 샘 모양 (tools.yaml effect.film leak 선택지와 같은 이름, 'none' 은 없음). 그림 파일 없이 코드로 그린다.
const Map<String, LeakLook> leakLooks = {
  'warm': (
    a: Offset(1.04, 0.18),
    ra: 0.62,
    b: Offset(0.82, -0.06),
    rb: 0.32,
    core: Color(0xFFFF6A1A),
    rim: Color(0xFFFFB347),
  ),
  'rose': (
    a: Offset(-0.04, 0.78),
    ra: 0.6,
    b: Offset(0.14, 1.06),
    rb: 0.3,
    core: Color(0xFFFF3D6E),
    rim: Color(0xFFFFA3C2),
  ),
  'gold': (
    a: Offset(1.04, 0.86),
    ra: 0.58,
    b: Offset(0.7, 1.06),
    rb: 0.3,
    core: Color(0xFFFFA800),
    rim: Color(0xFFFFE08A),
  ),
  'dawn': (
    a: Offset(-0.04, 0.12),
    ra: 0.6,
    b: Offset(0.26, -0.06),
    rb: 0.3,
    core: Color(0xFF6F9CFF),
    rim: Color(0xFFE6B8FF),
  ),
};

/// 먼지 한 톨 (결과 칸 0~1 자리). `hair` 면 짧게 굽은 털, 아니면 점. `light` 면 밝은 먼지 (인화지 위 먼지처럼 희게).
typedef DustSpeck = ({
  double x,
  double y,
  double size,
  double angle,
  double bend,
  bool hair,
  bool light,
  double alpha,
});

/// 먼지 자리 (늘 같은 목록). 막대는 앞에서부터 몇 개를 그릴지만 정한다 — 막대를 움직여도 먼지가 튀어 다니지 않는다.
const maxDust = 140;
final List<DustSpeck> dustSpecks = _makeDust();

List<DustSpeck> _makeDust() {
  final rnd = math.Random(0x5EED);
  return [
    for (var i = 0; i < maxDust; i++)
      (
        x: rnd.nextDouble(),
        y: rnd.nextDouble(),
        size: 0.3 + rnd.nextDouble() * 0.7,
        angle: rnd.nextDouble() * math.pi,
        bend: (rnd.nextDouble() - 0.5) * 1.2,
        // 열에 하나는 털, 다섯에 하나는 어두운 먼지.
        hair: i % 10 == 3,
        light: i % 5 != 1,
        alpha: 0.45 + rnd.nextDouble() * 0.55,
      ),
  ];
}

/// 반짝이 후보 자리 하나 (원본 그림 기준 0~1) 와 세기 0~1.
typedef SparklePoint = ({double x, double y, double strength});

/// 반짝이를 찾을 때 보는 그림의 긴 변 — 미리보기·저장이 같은 크기로 풀어서 같은 자리를 고른다.
const sparkleSearchLongEdge = 480;

/// 후보를 이만큼까지 찾아 둔다. 실제로 그리는 수는 세기 막대로 정한다.
const maxSparkles = 60;

/// 사진 [rgba]([w]×[h], 원본 방향)에서 반짝이 자리를 고른다. 같은 입력이면 늘 같은 결과.
///
/// - highlights: 주변보다 밝은 점(밝기 0.78 이상) — 하이라이트·빛망울에 붙는다.
/// - face: 얼굴 테두리 안쪽 둘레와 볼 위. 얼굴이 없으면 highlights.
/// - glasses: 눈가 둘레 (실제 안경 테 감지는 네이티브 엔진에서). 얼굴이 없으면 highlights.
/// - all: highlights 반 + 사진 전체에 고르게 반.
List<SparklePoint> findSparkles(
  Uint8List rgba,
  int w,
  int h, {
  String source = 'highlights',
  List<FaceGeometry> faces = const [],
}) {
  final usable = [
    for (final f in faces)
      if (f.usable) f,
  ];
  double lum(int x, int y) {
    final i = (y * w + x) * 4;
    return (0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2]) / 255;
  }

  return _pick(source, usable, () => _highlightPoints(lum, w, h));
}

/// [findSparkles] 와 같은 고르기를 밝기만 있는 그림([luma] 0~255, [w]×[h])에서 — 카메라 프레임의 Y 칸을 그대로 쓴다.
List<SparklePoint> findSparklesLuma(
  Uint8List luma,
  int w,
  int h, {
  String source = 'highlights',
  List<FaceGeometry> faces = const [],
}) {
  final usable = [
    for (final f in faces)
      if (f.usable) f,
  ];
  return _pick(source, usable, () => _highlightPoints((x, y) => luma[y * w + x] / 255, w, h));
}

List<SparklePoint> _pick(
  String source,
  List<FaceGeometry> faces,
  List<SparklePoint> Function() bright,
) => switch (source) {
  'face' when faces.isNotEmpty => _facePoints(faces, ring: true),
  'glasses' when faces.isNotEmpty => _facePoints(faces, ring: false),
  'all' => _interleave(bright(), _spreadPoints()),
  _ => bright(),
};

List<SparklePoint> _highlightPoints(double Function(int x, int y) lum, int w, int h) {
  if (w < 3 || h < 3) return const [];

  final step = math.max(2, math.max(w, h) ~/ 160);
  final ring = step * 3;
  // 반짝이 자리 = 주변보다 튀는 밝은 점 (빛망울·목걸이·눈빛·물방울). 밝기만 보면 밝은 피부 전체에 뿌려진다.
  final cands = <(double, int, int)>[];
  for (var y = ring; y < h - ring; y += step) {
    for (var x = ring; x < w - ring; x += step) {
      final l = lum(x, y);
      if (l < 0.55) continue;
      var peak = true;
      for (var dy = -step; dy <= step && peak; dy += step) {
        for (var dx = -step; dx <= step; dx += step) {
          if ((dx != 0 || dy != 0) && lum(x + dx, y + dy) > l) {
            peak = false;
            break;
          }
        }
      }
      if (!peak) continue;
      var around = 0.0;
      for (var k = 0; k < 8; k++) {
        final a = k * math.pi / 4;
        around += lum(x + (math.cos(a) * ring).round(), y + (math.sin(a) * ring).round());
      }
      final contrast = l - around / 8;
      if (contrast > 0.05) cands.add((contrast * l, x, y));
    }
  }
  // 튀는 점이 없으면(밋밋한 사진) 가장 밝은 칸들로.
  if (cands.isEmpty) {
    for (var y = step; y < h - step; y += step * 2) {
      for (var x = step; x < w - step; x += step * 2) {
        cands.add((lum(x, y), x, y));
      }
    }
  }
  cands.sort((a, b) {
    final c = b.$1.compareTo(a.$1);
    if (c != 0) return c;
    final d = a.$3.compareTo(b.$3);
    return d != 0 ? d : a.$2.compareTo(b.$2);
  });
  // 서로 너무 붙지 않게 (긴 변의 6%).
  final minGap = math.max(w, h) * 0.06;
  final out = <SparklePoint>[];
  for (final (l, x, y) in cands) {
    if (out.length >= maxSparkles) break;
    final px = x / w;
    final py = y / h;
    final crowded = out.any((p) {
      final dx = (p.x - px) * w;
      final dy = (p.y - py) * h;
      return dx * dx + dy * dy < minGap * minGap;
    });
    if (crowded) continue;
    out.add((x: px, y: py, strength: (0.4 + l * 2).clamp(0.4, 1.0)));
  }
  return out;
}

/// 얼굴 둘레 펄: 테두리를 얼굴 중심 쪽으로 조금 당긴 고리 + 볼 위 (ring) / 눈가 둘레 (ring == false).
List<SparklePoint> _facePoints(List<FaceGeometry> faces, {required bool ring}) {
  final rnd = math.Random(7);
  final out = <SparklePoint>[];
  final per = maxSparkles ~/ faces.length;
  for (final f in faces) {
    final c = f.center;
    final pts = <SparklePoint>[];
    if (ring) {
      for (var i = 0; i < per; i++) {
        final o = f.oval[(i * 7) % f.oval.length];
        // 테두리 둘레 (0.9~1.12) — 머리카락·얼굴 가장자리에 걸친 고운 펄 (볼 한가운데는 피한다).
        final k = 0.9 + rnd.nextDouble() * 0.22;
        pts.add((
          x: c.dx + (o.dx - c.dx) * k,
          y: c.dy + (o.dy - c.dy) * k,
          strength: 0.5 + rnd.nextDouble() * 0.5,
        ));
      }
    } else {
      for (final eye in [f.leftEye, f.rightEye]) {
        final e = FaceGeometry.meanOf(eye);
        final r = (eye.map((p) => (p - e).distance).fold<double>(0, math.max)) * 1.6;
        for (var i = 0; i < per ~/ 2; i++) {
          final a = i / (per ~/ 2) * math.pi * 2 + rnd.nextDouble() * 0.4;
          final k = 0.9 + rnd.nextDouble() * 0.5;
          pts.add((
            x: e.dx + math.cos(a) * r * k,
            y: e.dy + math.sin(a) * r * k * 0.7,
            strength: 0.5 + rnd.nextDouble() * 0.5,
          ));
        }
      }
    }
    out.addAll(pts);
  }
  return out.take(maxSparkles).toList();
}

List<SparklePoint> _spreadPoints() {
  final rnd = math.Random(11);
  return [
    for (var i = 0; i < maxSparkles; i++)
      (
        x: 0.04 + rnd.nextDouble() * 0.92,
        y: 0.04 + rnd.nextDouble() * 0.92,
        strength: 0.4 + rnd.nextDouble() * 0.5,
      ),
  ];
}

List<SparklePoint> _interleave(List<SparklePoint> a, List<SparklePoint> b) {
  final out = <SparklePoint>[];
  for (var i = 0; out.length < maxSparkles && (i < a.length || i < b.length); i++) {
    if (i < a.length) out.add(a[i]);
    if (i < b.length && out.length < maxSparkles) out.add(b[i]);
  }
  return out;
}

/// 사진을 [sparkleSearchLongEdge] 로 풀어 RGBA 로 (미리보기·저장 공통 입력).
Future<(Uint8List, int, int)?> sparkleSearchPixels(ui.Image small) async {
  // 기다리는 사이에 사진이 바뀌어 그림이 놓일 수 있다 → 크기를 먼저 읽는다.
  final (w, h) = (small.width, small.height);
  final data = await small.toByteData();
  return data == null ? null : (data.buffer.asUint8List(), w, h);
}

/// '살짝 흐리게' 겹의 진하기와 흐림 폭(긴 변 비율), 뽀샤시 퍼짐 — 저장과 카메라 셰이더가 같은 값을 쓴다.
double softMix(double soft) => (soft * 0.85).clamp(0, 1);
double softSigma(double size) => (1 + size * 7) / 1000;
double bloomSpread(double size) => 0.5 + size;

/// 그레인 무늬 (256×256 회색 잡음, 늘 같은 무늬). 한 번만 만든다.
/// [color] 면 칸마다 빨강·초록·파랑이 따로 노는 색 알갱이 (작은 센서의 어두운 곳 노이즈).
Future<ui.Image> grainTile({bool color = false}) =>
    color ? _colorGrain ??= _makeGrain(color: true) : _grain ??= _makeGrain();
Future<ui.Image>? _grain;
Future<ui.Image>? _colorGrain;

/// 시험마다 시간 흐름(가짜 시계)이 달라 앞 시험이 만들다 만 무늬를 물려받으면 영영 기다린다 → 시험 앞에서 비운다.
@visibleForTesting
void resetGrainTiles() => _grain = _colorGrain = null;

/// 효과가 쓰는 알갱이 무늬 (없으면 null).
Future<GrainTiles> grainFor(Effects e) async => (
  gray: e.grain > 0 ? await grainTile() : null,
  color: e.grain > 0 && e.grainColor > 0 ? await grainTile(color: true) : null,
);

/// 알갱이 겹의 무늬 크기와 진하기 (회색·색). 무늬 한 칸 크기는 긴 변 비율 — 미리보기(작은 칸)와 저장(큰 그림),
/// 동영상 셰이더가 같은 결로 보인다.
({double scale, double gray, double color}) grainMix(Effects e, double long) => (
  scale: long / 1400 * (0.6 + e.grainSize * 1.4),
  gray: (e.grain * 0.55 * (1 - e.grainColor)).clamp(0, 1),
  color: (e.grain * 0.55 * e.grainColor).clamp(0, 1),
);

/// [e] 에서 고른 갈래만 남긴 것 (동영상은 갈래마다 다른 겹에 그린다, ADR 0048).
/// [light] = 플래시·빛 샘·비네트, [dust] = 먼지, [sparkle] = 반짝이.
Effects onlyEffects(Effects e, {bool light = false, bool dust = false, bool sparkle = false}) => (
  grain: 0,
  grainSize: e.grainSize,
  grainColor: 0,
  vignette: light ? e.vignette : 0,
  halation: 0,
  sparkle: sparkle ? e.sparkle : 0,
  sparkleSize: e.sparkleSize,
  sparkleStyle: e.sparkleStyle,
  sparkleSource: e.sparkleSource,
  leak: light ? e.leak : 'none',
  dust: dust ? e.dust : 0,
  bloom: 0,
  bloomSize: e.bloomSize,
  flash: light ? e.flash : 0,
  soft: 0,
  softSize: e.softSize,
);

/// 두 무늬를 다 준비할 때 (미리보기는 막대를 움직이는 중에 기다리지 않게 미리 만들어 둔다).
final Effects allGrain = grainOnly(1, color: 1);

Effects grainOnly(double amount, {double color = 0}) => (
  grain: amount,
  grainSize: noEffects.grainSize,
  grainColor: color,
  vignette: 0,
  halation: 0,
  sparkle: 0,
  sparkleSize: noEffects.sparkleSize,
  sparkleStyle: noEffects.sparkleStyle,
  sparkleSource: noEffects.sparkleSource,
  leak: 'none',
  dust: 0,
  bloom: 0,
  bloomSize: noEffects.bloomSize,
  flash: 0,
  soft: 0,
  softSize: noEffects.softSize,
);

/// 알갱이 무늬 두 장: 밝기만 흔들리는 것, 색까지 흔들리는 것.
typedef GrainTiles = ({ui.Image? gray, ui.Image? color});
const GrainTiles noGrain = (gray: null, color: null);

Future<ui.Image> _makeGrain({bool color = false}) {
  const n = 256;
  final px = Uint8List(n * n * 4);
  // 늘 같은 무늬 (선형 합동 난수, 균등 셋의 합 ≈ 가우스).
  var s = 0x2545F491;
  double next() {
    s = (s * 1103515245 + 12345) & 0x7fffffff;
    return s / 0x7fffffff;
  }

  for (var i = 0; i < n * n; i++) {
    int speck() {
      final g = ((next() + next() + next()) / 3 - 0.5) * 2; // -1~1, 가운데로 몰림
      return (128 + g * 110).round().clamp(0, 255);
    }

    final v = speck();
    px[i * 4] = v;
    px[i * 4 + 1] = color ? speck() : v;
    px[i * 4 + 2] = color ? speck() : v;
    px[i * 4 + 3] = 255;
  }
  final done = Completer<ui.Image>();
  ui.decodeImageFromPixels(px, n, n, ui.PixelFormat.rgba8888, done.complete);
  return done.future;
}

/// 효과를 [out] 칸에 그린다 (색·톤 단계를 그린 다음 위에). [twinkle] 은 0~1 반짝임 박자 (카메라만). [toOut] 은 원본 그림 0~1 좌표를 결과 칸 좌표로 옮긴다.
/// [withBase] 는 원본 그림을 레시피와 같은 자리에 그리는 함수 (빛번짐용, 층 칠하기 · 그림 칠하기).
/// [result] 는 이 단계 앞까지 끝난 사진(색·톤·화장)을 다시 그리는 함수 — '살짝 흐리게'가 그 위에 흐린 겹을 얹는다.
void paintEffects(
  Canvas canvas,
  Size out,
  Effects e, {
  required Offset? Function(double x, double y) toOut,
  required void Function(Canvas canvas, Paint layer, Paint image) withBase,
  List<SparklePoint> sparkles = const [],
  GrainTiles grain = noGrain,
  double? twinkle,
  void Function(Canvas canvas)? result,
}) {
  final long = math.max(out.width, out.height);
  final area = Offset.zero & out;
  canvas
    ..save()
    ..clipRect(area);
  if (e.soft > 0 && result != null) {
    // 살짝 흐리게: 끝난 사진 위에 흐린 겹을 반투명으로. 또렷한 결은 남고 경계만 물러진다
    // (전부 흐리면 초점 나간 사진이 된다). 크기는 긴 변 비율이라 미리보기와 저장이 같다.
    final sigma = long * softSigma(e.softSize);
    canvas.saveLayer(
      area,
      Paint()
        ..color = Color.fromRGBO(0, 0, 0, softMix(e.soft))
        ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.clamp),
    );
    result(canvas);
    canvas.restore();
  }
  if (e.flash > 0) _paintFlash(canvas, area, long, e.flash);
  if (e.halation > 0) {
    // 아주 밝은 곳(밝기 0.75↑)만 남겨 빨강~주황으로 물들이고 흐려서 화면 섞기.
    // 필름처럼 불빛 바로 둘레는 진하게, 그 바깥은 넓고 옅게 두 겹.
    final extract = ColorFilter.matrix([
      for (final k in [1.0, 0.35, 0.08]) ...[
        4 * 0.2126 * k,
        4 * 0.7152 * k,
        4 * 0.0722 * k,
        0,
        -765 * k,
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
    for (final (div, a) in [(150.0, 0.9), (42.0, 0.55)]) {
      final sigma = long / div;
      withBase(
        canvas,
        Paint()
          ..blendMode = BlendMode.screen
          ..color = Color.fromRGBO(0, 0, 0, (e.halation * a).clamp(0, 1))
          ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = extract,
      );
    }
  }
  if (e.bloom > 0) {
    // 뽀샤시 (안개 필터 느낌): 밝은 곳(밝기 0.6↑)만 거의 흰빛으로 뽑아 작은·큰 흐림 두 겹을 화면 섞기.
    // 어두운 곳은 뽑히지 않아 검정이 뜨지 않는다. 빛번짐(붉은 둘레)과 달리 색이 거의 그대로.
    final extract = ColorFilter.matrix([
      for (final k in [1.0, 0.98, 0.94]) ...[
        2.5 * 0.2126 * k,
        2.5 * 0.7152 * k,
        2.5 * 0.0722 * k,
        0,
        -1.5 * 255 * k,
      ],
      0,
      0,
      0,
      1,
      0,
    ]);
    final spread = bloomSpread(e.bloomSize);
    for (final (div, a) in [(90.0, 0.55), (28.0, 0.4)]) {
      final sigma = long / div * spread;
      withBase(
        canvas,
        Paint()
          ..blendMode = BlendMode.screen
          ..color = Color.fromRGBO(0, 0, 0, (e.bloom * a).clamp(0, 1))
          ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        Paint()
          ..filterQuality = FilterQuality.medium
          ..colorFilter = extract,
      );
    }
  }
  final leak = leakLooks[e.leak];
  if (leak != null) {
    // 화면 섞기: 밝은 곳은 거의 그대로, 어두운 곳만 빛으로 물든다 (실제 빛 샘처럼).
    for (final (at, r, a) in [(leak.a, leak.ra, 0.85), (leak.b, leak.rb, 0.6)]) {
      final c = Offset(at.dx * out.width, at.dy * out.height);
      canvas.drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.screen
          ..shader = ui.Gradient.radial(
            c,
            long * r,
            [
              leak.core.withValues(alpha: a),
              leak.rim.withValues(alpha: a * 0.45),
              leak.rim.withValues(alpha: 0),
            ],
            const [0, 0.42, 1],
          ),
      );
    }
  }
  if (e.vignette != 0) {
    final dark = e.vignette > 0;
    final a = e.vignette.abs().clamp(0.0, 1.0) * 0.6;
    final edge = (255 * (1 - a)).round();
    // 어둡게: 흰색(그대로)에서 가장자리만 회색으로 곱하기. 밝게: 투명에서 가장자리만 흰빛으로 화면 섞기.
    final colors = dark
        ? [const Color(0xFFFFFFFF), const Color(0xFFFFFFFF), Color.fromRGBO(edge, edge, edge, 1)]
        : [const Color(0x00000000), const Color(0x00000000), Color.fromRGBO(255, 255, 255, a)];
    canvas.drawRect(
      area,
      Paint()
        ..blendMode = dark ? BlendMode.multiply : BlendMode.screen
        ..shader = ui.Gradient.radial(area.center, long * 0.75, colors, const [0, 0.55, 1]),
    );
  }
  if (e.grain > 0) {
    final g = grainMix(e, long);
    final scale = g.scale;
    for (final (tile, alpha) in [(grain.gray, g.gray), (grain.color, g.color)]) {
      if (tile == null || alpha <= 0) continue;
      canvas.drawRect(
        area,
        Paint()
          ..blendMode = BlendMode.overlay
          ..color = Color.fromRGBO(0, 0, 0, alpha)
          ..shader = ImageShader(
            tile,
            TileMode.repeated,
            TileMode.repeated,
            Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]),
          ),
      );
    }
  }
  if (e.dust > 0) _paintDust(canvas, out, long, e.dust);
  if (e.sparkle > 0 && sparkles.isNotEmpty) {
    final count = (sparkles.length * e.sparkle).ceil().clamp(1, sparkles.length);
    // 크기: 긴 변 비율. 기본(size 0.4)이면 긴 변의 1.4% — 고운 펄 느낌. 셋 중 하나는 빛 갈래 없는 작은 점.
    final base = long * (0.006 + e.sparkleSize * 0.02);
    for (var i = 0; i < count; i++) {
      final p = sparkles[i];
      final at = toOut(p.x, p.y);
      if (at == null || !area.contains(at)) continue;
      // 반짝임 (카메라 실시간): 점마다 다른 박자로 밝기·크기가 살짝 오르내린다. 저장 그림은 [twinkle] 없이 그대로.
      final tw = twinkle == null
          ? 1.0
          : 0.55 + 0.45 * math.sin((twinkle + i * 0.382) * math.pi * 2);
      final r =
          base * (0.55 + 0.55 * p.strength) * const [1.0, 0.7, 0.45][i % 3] * (0.8 + 0.2 * tw);
      final alpha = (0.45 + 0.55 * e.sparkle) * (0.6 + 0.4 * p.strength) * tw;
      _drawSparkle(canvas, at, r, i % 3 == 2 ? 'dot' : e.sparkleStyle, i, alpha.clamp(0, 1));
    }
  }
  canvas.restore();
}

/// 정면 플래시 (디카·일회용 느낌): 빛이 렌즈 바로 옆에서 나와 가까운 가운데만 환하고, 멀어질수록 급히 어두워진다.
/// 가운데는 빛을 **곱해서** 밝힌다(닷지) — 흰빛을 더하면 검은 머리·동공까지 뿌옇게 떠서 안개처럼 보인다.
/// 흰 옷·이마처럼 원래 밝은 곳은 하얗게 날아가는데, 그게 플래시 사진이다.
void _paintFlash(Canvas canvas, Rect area, double long, double amount) {
  final a = amount.clamp(0.0, 1.0);
  final c = Offset(area.width * 0.5, area.height * 0.42);
  int gray(double v) => (255 * v).round().clamp(0, 255);
  final edge = gray(1 - 0.78 * a);
  final mid = gray(1 - 0.3 * a);
  paintFlashDodge(canvas, area, long, a);
  canvas.drawRect(
    area,
    Paint()
      ..blendMode = BlendMode.multiply
      ..shader = ui.Gradient.radial(
        c,
        long * 0.72,
        [
          const Color(0xFFFFFFFF),
          const Color(0xFFFFFFFF),
          Color.fromRGBO(mid, mid, mid, 1),
          Color.fromRGBO(edge, edge, edge, 1),
        ],
        const [0, 0.34, 0.64, 1],
      ),
  );
}

/// 플래시의 밝히는 겹. 동영상은 닷지를 셰이더가 하니 값만 필요해 [blend] 를 바꿔 검은 바탕에 그린다 (ADR 0048).
void paintFlashDodge(
  Canvas canvas,
  Rect area,
  double long,
  double amount, {
  BlendMode blend = BlendMode.colorDodge,
}) {
  final a = amount.clamp(0.0, 1.0);
  int gray(double v) => (255 * v).round().clamp(0, 255);
  // 닷지 s → 밝기 1/(1-s) 배. 0.36 이면 가운데 약 1.56배.
  final hot = gray(0.36 * a);
  final warm = gray(0.17 * a);
  canvas.drawRect(
    area,
    Paint()
      ..blendMode = blend
      ..shader = ui.Gradient.radial(
        Offset(area.width * 0.5, area.height * 0.42),
        long * 0.46,
        [
          Color.fromRGBO(hot, hot, hot, 1),
          Color.fromRGBO(warm, warm, warm, 1),
          const Color(0xFF000000),
        ],
        const [0, 0.55, 1],
      ),
  );
}

/// 먼지: 크기는 긴 변 비율이라 미리보기와 저장이 같은 결로 보인다.
void _paintDust(Canvas canvas, Size out, double long, double amount) {
  final count = (maxDust * amount.clamp(0.0, 1.0)).ceil();
  final strength = 0.55 + 0.45 * amount;
  final dot = Paint()..isAntiAlias = true;
  final hair = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeWidth = math.max(0.6, long * 0.0009);
  for (var i = 0; i < count; i++) {
    final d = dustSpecks[i];
    final c = Offset(d.x * out.width, d.y * out.height);
    final color = (d.light ? const Color(0xFFFFFCF4) : const Color(0xFF1A1714)).withValues(
      alpha: (d.alpha * strength * (d.light ? 0.8 : 0.6)).clamp(0, 1),
    );
    if (d.hair) {
      final len = long * (0.008 + 0.022 * d.size);
      final dir = Offset(math.cos(d.angle), math.sin(d.angle)) * (len / 2);
      final side = Offset(-dir.dy, dir.dx) * d.bend;
      canvas.drawPath(
        Path()
          ..moveTo(c.dx - dir.dx, c.dy - dir.dy)
          ..quadraticBezierTo(c.dx + side.dx, c.dy + side.dy, c.dx + dir.dx, c.dy + dir.dy),
        hair..color = color,
      );
    } else {
      canvas.drawCircle(c, math.max(0.5, long * (0.0006 + 0.0018 * d.size)), dot..color = color);
    }
  }
}

/// 반짝이 모양 하나. 밝게 더하기(plus)로 그려 밝은 곳에선 빛처럼, 어두운 곳에선 점처럼 보인다.
void _drawSparkle(Canvas canvas, Offset c, double r, String style, int i, double alpha) {
  final color = switch (style) {
    'gold' => const Color(0xFFFFD98A),
    'rainbow' => HSVColor.fromAHSV(1, (i * 47) % 360, 0.45, 1).toColor(),
    'heart' => const Color(0xFFFFC2D6),
    'snow' => const Color(0xFFE8F4FF),
    _ => const Color(0xFFFFFBF2),
  };
  final glow = Paint()
    ..blendMode = BlendMode.plus
    ..shader = ui.Gradient.radial(c, r * 0.9, [
      color.withValues(alpha: alpha * 0.55),
      color.withValues(alpha: 0),
    ]);
  canvas.drawCircle(c, r * 0.9, glow);
  final ray = Paint()
    ..blendMode = BlendMode.plus
    ..color = color.withValues(alpha: alpha)
    ..style = PaintingStyle.fill;
  switch (style) {
    case 'heart':
      canvas.drawPath(_heart(c, r * 0.55), ray);
    case 'snow':
      final line = Paint()
        ..blendMode = BlendMode.plus
        ..color = color.withValues(alpha: alpha)
        ..strokeWidth = math.max(1, r * 0.09)
        ..strokeCap = StrokeCap.round;
      for (var k = 0; k < 6; k++) {
        final a = k * math.pi / 3;
        canvas.drawLine(c, c + Offset(math.cos(a), math.sin(a)) * r * 0.75, line);
      }
    case 'dot':
      canvas.drawCircle(c, math.max(0.8, r * 0.18), ray);
    case 'cross':
      canvas
        ..drawPath(_star(c, r, r * 0.06, 4, 0), ray)
        ..drawPath(_star(c, r * 0.5, r * 0.05, 4, math.pi / 4), ray);
    default: // star · gold · rainbow: 네 갈래 빛
      canvas.drawPath(_star(c, r, r * 0.12, 4, 0), ray);
  }
}

/// 가운데 [c] 에서 [n] 갈래로 뻗는 가는 별 (갈래 끝 [r], 허리 [w]).
Path _star(Offset c, double r, double w, int n, double rot) {
  final path = Path();
  for (var k = 0; k < n * 2; k++) {
    final a = rot + k * math.pi / n;
    final d = k.isEven ? r : w;
    final p = c + Offset(math.cos(a), math.sin(a)) * d;
    if (k == 0) {
      path.moveTo(p.dx, p.dy);
    } else {
      path.lineTo(p.dx, p.dy);
    }
  }
  return path..close();
}

Path _heart(Offset c, double s) => Path()
  ..moveTo(c.dx, c.dy + s * 0.9)
  ..cubicTo(c.dx - s * 1.4, c.dy - s * 0.1, c.dx - s * 0.7, c.dy - s * 1.2, c.dx, c.dy - s * 0.45)
  ..cubicTo(c.dx + s * 0.7, c.dy - s * 1.2, c.dx + s * 1.4, c.dy - s * 0.1, c.dx, c.dy + s * 0.9)
  ..close();
