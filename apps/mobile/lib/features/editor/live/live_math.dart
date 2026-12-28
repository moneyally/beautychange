import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show Offset, Size;

import 'package:beautychange/features/editor/live/face_warp.dart';
import 'package:beautychange/features/editor/live/live_bend.dart';
import 'package:beautychange/features/editor/live/live_color.dart';
import 'package:beautychange/features/editor/live/live_decor.dart';
import 'package:beautychange/features/editor/live/live_draw.dart';
import 'package:beautychange/features/editor/live/live_effects.dart';
import 'package:beautychange/features/editor/live/live_heal.dart';
import 'package:beautychange/features/editor/live/live_makeup.dart';
import 'package:beautychange/features/editor/live/live_mosaic.dart';
import 'package:beautychange/features/editor/live/live_person.dart';
import 'package:beautychange/features/editor/live/live_stamp.dart';
import 'package:beautychange/features/editor/live/live_tint.dart';
import 'package:beautychange/features/editor/live/per_face.dart';
import 'package:beautychange/features/editor/live/push_field.dart';
import 'package:edit_core/edit_core.dart';
import 'package:flutter/foundation.dart' show immutable;

/// 실시간 렌더러가 그리는 값 계산 (ADR 0016). 픽셀 바깥 계산만 — 화면·파일 일은 live_photo / dart_exporter.

/// 3D LUT 표 (sRGB 0~1). data[((b·size+g)·size+r)·3 + 채널].
/// 사면체 보간은 packages/edit_core/lib/src/lut/lut3d.dart `Lut3D.sample`·`shaders/filter.frag` 와 같은 식 (시험이 값으로 대조).
class LutTable {
  new(this.size, this.data) : assert(data.length == size * size * size * 3, 'data length');

  factory identity(int size) {
    final data = Float32List(size * size * size * 3);
    final n = size - 1;
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final i = ((b * size + g) * size + r) * 3;
          data[i] = r / n;
          data[i + 1] = g / n;
          data[i + 2] = b / n;
        }
      }
    }
    return LutTable(size, data);
  }

  /// 앱 LUT PNG 를 풀어 낸 RGB(또는 RGBA) 픽셀 (가로 size², 세로 size, 채널 0~[maxValue]).
  factory fromStrip(int size, List<int> pixels, {required int channels, required int maxValue}) {
    final data = Float32List(size * size * size * 3);
    final w = size * size;
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final p = (g * w + r + b * size) * channels;
          final i = ((b * size + g) * size + r) * 3;
          data[i] = pixels[p] / maxValue;
          data[i + 1] = pixels[p + 1] / maxValue;
          data[i + 2] = pixels[p + 2] / maxValue;
        }
      }
    }
    return LutTable(size, data);
  }

  final int size;
  final Float32List data;

  /// 피부 보호([amount] 0~1, filters.yaml skin_protect/100)를 표 안에 구운 새 표. 실시간 렌더러는 얼굴 마스크가
  /// 없어 피부 보호가 '원래 색'만의 함수가 되므로 표 칸마다 한 번만 계산하면 된다 (그리는 비용 0).
  LutTable withSkinProtect(double amount) {
    if (amount <= 0) return this;
    final out = Float32List.fromList(data);
    final n = size - 1;
    for (var b = 0; b < size; b++) {
      for (var g = 0; g < size; g++) {
        for (var r = 0; r < size; r++) {
          final i = ((b * size + g) * size + r) * 3;
          final p = protectSkin(
            (r: r / n, g: g / n, b: b / n),
            (r: data[i], g: data[i + 1], b: data[i + 2]),
            amount,
          );
          out[i] = p.r;
          out[i + 1] = p.g;
          out[i + 2] = p.b;
        }
      }
    }
    return LutTable(size, out);
  }

  /// 사면체 보간. [out] 에 r·g·b (0~1) 를 쓴다.
  void sampleInto(double r, double g, double b, Float32List out) {
    final n = size - 1;
    final fr = r.clamp(0.0, 1.0) * n;
    final fg = g.clamp(0.0, 1.0) * n;
    final fb = b.clamp(0.0, 1.0) * n;
    final r0 = fr.floor().clamp(0, n - 1);
    final g0 = fg.floor().clamp(0, n - 1);
    final b0 = fb.floor().clamp(0, n - 1);
    final dr = fr - r0;
    final dg = fg - g0;
    final db = fb - b0;
    int at(int rr, int gg, int bb) => ((bb * size + gg) * size + rr) * 3;
    final c000 = at(r0, g0, b0);
    final c111 = at(r0 + 1, g0 + 1, b0 + 1);
    late final int c1;
    late final int c2;
    late final double w0;
    late final double w1;
    late final double w2;
    late final double w3;
    if (dr >= dg) {
      if (dg >= db) {
        (c1, c2) = (at(r0 + 1, g0, b0), at(r0 + 1, g0 + 1, b0));
        (w0, w1, w2, w3) = (1 - dr, dr - dg, dg - db, db);
      } else if (dr >= db) {
        (c1, c2) = (at(r0 + 1, g0, b0), at(r0 + 1, g0, b0 + 1));
        (w0, w1, w2, w3) = (1 - dr, dr - db, db - dg, dg);
      } else {
        (c1, c2) = (at(r0, g0, b0 + 1), at(r0 + 1, g0, b0 + 1));
        (w0, w1, w2, w3) = (1 - db, db - dr, dr - dg, dg);
      }
    } else if (db > dg) {
      (c1, c2) = (at(r0, g0, b0 + 1), at(r0, g0 + 1, b0 + 1));
      (w0, w1, w2, w3) = (1 - db, db - dg, dg - dr, dr);
    } else if (db > dr) {
      (c1, c2) = (at(r0, g0 + 1, b0), at(r0, g0 + 1, b0 + 1));
      (w0, w1, w2, w3) = (1 - dg, dg - db, db - dr, dr);
    } else {
      (c1, c2) = (at(r0, g0 + 1, b0), at(r0 + 1, g0 + 1, b0));
      (w0, w1, w2, w3) = (1 - dg, dg - dr, dr - db, db);
    }
    for (var k = 0; k < 3; k++) {
      out[k] = data[c000 + k] * w0 + data[c1 + k] * w1 + data[c2 + k] * w2 + data[c111 + k] * w3;
    }
  }
}

/// RGBA 8비트 픽셀에 LUT 를 [amount](0~1) 만큼 씌운다 (원본과 sRGB 에서 섞음 — filter.frag '강도 섞기'와 같음).
/// Isolate 에서 돌리도록 최상위 함수로 둔다.
Uint8List applyLutRgba(Uint8List rgba, LutTable lut, double amount) {
  final out = Uint8List(rgba.length);
  final s = Float32List(3);
  final a = amount.clamp(0.0, 1.0);
  const k = 1 / 255;
  for (var i = 0; i < rgba.length; i += 4) {
    final r = rgba[i] * k;
    final g = rgba[i + 1] * k;
    final b = rgba[i + 2] * k;
    lut.sampleInto(r, g, b, s);
    // 8비트로 내릴 때 반올림 대신 '흩뿌려 내림'(디더): 하늘 같은 완만한 그라데이션의 계단을 없앤다.
    // 픽셀마다 같은 값을 세 채널에 써서 회색이 색 잡음을 얻지 않고, 정수 값(강도 0)은 그대로 남는다.
    final d = ditherAt(i >> 2);
    out[i] = ((r + (s[0] - r) * a) * 255 + d).floor().clamp(0, 255);
    out[i + 1] = ((g + (s[1] - g) * a) * 255 + d).floor().clamp(0, 255);
    out[i + 2] = ((b + (s[2] - b) * a) * 255 + d).floor().clamp(0, 255);
    out[i + 3] = rgba[i + 3];
  }
  return out;
}

/// 픽셀 번호마다 늘 같은 0~1 값 (정수 해시) — 같은 사진이면 미리보기·저장이 같은 결과.
double ditherAt(int i) {
  var x = (i * 0x9E3779B1) & 0xffffffff;
  x ^= x >> 15;
  x = (x * 0x85EBCA6B) & 0xffffffff;
  x ^= x >> 13;
  return (x & 0xffff) / 65536;
}

/// adjust.basic 값 중 실시간 렌더러가 그리는 것. 나머지(하이라이트·그림자·선명도·생동감)는 픽셀별 곡선이라
/// 네이티브 엔진이 붙을 때까지 숨긴다 (ADR 0016).
const liveAdjustParams = {
  'brightness',
  'exposure',
  'contrast',
  'saturation',
  'temperature',
  'tint',
  'fade',
  // 톤 단계 (shaders/live_tone.frag): 밝은 곳·어두운 곳·중간 대비·덜 진한 색만.
  'highlights',
  'shadows',
  'vibrance',
  'clarity',
  // 또렷하게(이웃 4칸과의 차이)·안개 걷기(흐린 그림으로 잰 뿌연 정도) — 같은 톤 셰이더에서.
  'sharpen',
  'dehaze',
};

/// 톤 단계 값: 하이라이트 · 그림자 · 생동감 · 선명도 (-1~1, 셰이더 uTone 과 같은 순서) ·
/// 또렷하게 (0~1, uSharpen) · 안개 걷기 (-1~1, uDehaze. − 는 뿌옇게).
typedef Tone = ({
  double highlights,
  double shadows,
  double vibrance,
  double clarity,
  double sharpen,
  double dehaze,
});

const Tone noTone = (highlights: 0, shadows: 0, vibrance: 0, clarity: 0, sharpen: 0, dehaze: 0);

/// 또렷하게 (언샤프 마스크, GPUImageSharpenFilter 와 같은 이웃 4칸 모양): 가운데 밝기 − 이웃 4칸 평균 밝기를 키운다.
/// 이 차이보다 작으면 노이즈로 보고 무시한다.
const sharpenThreshold = 0.004;

/// 한 칸에 더하는 차이 상한 (테두리가 번쩍이지 않게).
const sharpenCap = 0.08;

/// 또렷하게 1 일 때 차이에 곱하는 값.
const sharpenGain = 1.5;

/// 이웃을 읽는 거리 (픽셀): 긴 변 1500 마다 1칸 — 미리보기와 저장의 느낌을 맞춘다. 셰이더도 같은 식.
double sharpenRadius(int width, int height) => math.max(1, math.max(width, height) / 1500);

/// 또렷하게에 쓰는 차이: 가운데 밝기 − 이웃 4칸 평균 밝기 (셰이더도 피부 보정 전 원본으로 잰다).
double sharpenDetail(Rgb c, List<Rgb> around) {
  double luma(Rgb v) => 0.2126 * v.r + 0.7152 * v.g + 0.0722 * v.b;
  var sum = 0.0;
  for (final a in around) {
    sum += luma(a);
  }
  return luma(c) - sum / around.length;
}

/// 안개 걷기: I = J·t + A·(1−t) 를 거꾸로 J = A + (I − A)/t (A = 밝은 회색 공기 빛). t 는 칸마다 '어두운 채널'로 찾지 않고
/// (US 20110188775 를 피한다) 흐린 그림의 밝기로 정한다 — 밝고 뿌연 곳일수록 많이. 걷어 낸 만큼 채도도 조금 돌려준다.
const hazeAir = 0.92;

/// 1 − t 의 상한 (안개 걷기 ±1 일 때).
const hazeMax = 0.4;

/// 1 − t 만큼 채도에 더하는 비율 (− 면 뿌옇게 하며 채도도 줄인다).
const hazeSat = 0.4;

/// 살색([warmSkinWeight])에서 안개 걷기를 덜 거는 비율 (1 = 안 건다). 얼굴이 빨갛게 진해지지 않게.
const hazeSkinGuard = 0.8;

/// 살색에서 또렷하게를 덜 거는 비율 (모공·잔주름을 키우지 않게).
const sharpenSkinGuard = 0.6;

/// 피부 보정 값 (skin.smooth·skin.tone·skin.shine·skin.detail). smooth·texture·shine·detail 0~1, warmth·brightness -1~1.
typedef Skin = ({
  double smooth,
  double texture,
  double warmth,
  double brightness,
  double shine,
  double detail,
});

const Skin noSkin = (smooth: 0, texture: 0, warmth: 0, brightness: 0, shine: 0, detail: 0);

/// 피부 보정 계산 (셰이더 live_tone.frag 와 같은 식, 0~1 sRGB). 톤보다 먼저.
///
/// 얼굴 마스크 대신 피부색 가중치([skinColorWeight])로 피부만 고른다. 매끈은 흐린 그림 쪽으로 섞되
/// 밝기 차이가 큰 경계(코·눈썹 가장자리)는 덜 섞고, 결(texture)만큼 원래 잔결을 다시 넣는다 — 플라스틱 피부 방지.
/// 근거: 피부 지도 + 경계 보존 흐림 + 고주파 되살리기 (US11645737B2, US10096089 공개 특허 방식과 같은 틀).
({double r, double g, double b}) skinOf(
  double r,
  double g,
  double b,
  ({double r, double g, double b}) blur,
  Skin s,
) {
  if (s == noSkin) return (r: r, g: g, b: b);
  // 피부 판단은 흐린 그림(주변 평균 색)으로 — 픽셀마다 하면 피부색 경계에 걸친 분홍 피부가 얼룩덜룩해진다(실측).
  final w = skinColorWeight(blur);
  if (w <= 0) return (r: r, g: g, b: b);
  double luma(double r, double g, double b) => 0.2126 * r + 0.7152 * g + 0.0722 * b;
  final d = (luma(r, g, b) - luma(blur.r, blur.g, blur.b)) / skinEdge;
  final edge = math.exp(-d * d);
  final k = s.smooth * w * edge;
  // 선명하게(결 살리기): 원래 잔결(원본 − 흐린 그림)을 피부에만 더 넣는다. 경계(눈썹·눈)는 덜 — 테두리 번쩍임 없게.
  final kd = s.detail * skinDetail * w * edge;
  double smooth(double c, double bc) => c + (bc + (c - bc) * s.texture - c) * k + (c - bc) * kd;
  var cr = smooth(r, blur.r);
  var cg = smooth(g, blur.g);
  var cb = smooth(b, blur.b);
  cr += (s.warmth * skinWarmth + s.brightness * skinBrightness) * w;
  cg += s.brightness * skinBrightness * w;
  cb += (-s.warmth * skinWarmth + s.brightness * skinBrightness) * w;
  final hi = smoothstep(0.72, 0.95, luma(cr, cg, cb));
  // 번들거림: 피부의 아주 밝은 반사만 밝기를 직접 눌러 준다 (반사가 흐림 반경보다 넓어도 듣게).
  final k2 = 1 - s.shine * w * hi * skinShine;
  cr *= k2;
  cg *= k2;
  cb *= k2;
  return (r: cr.clamp(0.0, 1.0), g: cg.clamp(0.0, 1.0), b: cb.clamp(0.0, 1.0));
}

/// 경계 판단 폭 (밝기 차이). 이보다 크게 다르면 매끈을 거의 안 건다.
const skinEdge = 0.12;

/// 피부톤 1 당 빨강·파랑 이동, 밝기 이동, 번들거림이 가장 밝은 곳을 눌러 주는 최대 비율.
const skinWarmth = 0.05;
const skinBrightness = 0.08;
const skinShine = 0.18;

/// 선명하게 1 일 때 잔결을 더 넣는 비율 (1 = 잔결 두 배).
const skinDetail = 0.8;

/// 곡선·색상별 조정 (adjust.curve · adjust.hsl) — 톤 셰이더 맨 끝 단계.
///
/// 실시간 렌더러의 색 순서: 필터 → 기본 조정 색 행렬 → 피부 → 톤 → 곡선 → 색상별 조정.
/// (편집 계획의 단계 순서와 같은 '조정 뒤 마무리' — 필터 표를 먼저 입히는 것은 기본 조정 행렬과 같은 이유, live_photo.dart.)
@immutable
class Finish {
  const new({this.curve, this.hsl});

  /// 256칸 × (r, g, b) 바이트 (셰이더에 256×1 그림으로 넘긴다). 곡선이 없으면 null.
  final Uint8List? curve;

  /// 색상 8 · 채도 8 · 밝기 8 (각 -1~1). 없으면 null.
  final List<double>? hsl;

  bool get active => curve != null || hsl != null;

  /// 같은 값이면 같은 글자 (셰이더 입력 그림을 다시 안 만들게).
  String get key => '${curve == null ? '' : Object.hashAll(curve!)}|${hsl?.join(',') ?? ''}';

  static Uint8List? curveBytes(Object? curve) {
    final t = ToneCurve.tables(curve is Map<String, Object?> ? curve : null);
    if (t == null) return null;
    final out = Uint8List(256 * 3);
    for (var i = 0; i < 256; i++) {
      out[i * 3] = (t.$1[i] * 255).round();
      out[i * 3 + 1] = (t.$2[i] * 255).round();
      out[i * 3 + 2] = (t.$3[i] * 255).round();
    }
    return out;
  }

  static List<double>? hslValues(Object? hsl) {
    final n = Hsl8.normalize(hsl);
    if (n == null) return null;
    return [
      for (var part = 0; part < 3; part++)
        for (final band in Hsl8.bands) (n[band]?[part] ?? 0) / 100,
    ];
  }
}

const noFinish = Finish();

/// 곡선 표 읽기 (셰이더의 256×1 그림 선형 읽기와 같은 식).
double _curveAt(Uint8List t, int ch, double v) {
  final p = v.clamp(0.0, 1.0) * 255;
  final i = p.floor().clamp(0, 254);
  final f = p - i;
  final a = t[i * 3 + ch] / 255;
  final b = t[(i + 1) * 3 + ch] / 255;
  return a + (b - a) * f;
}

/// 곡선 → 색상별 조정 한 픽셀 (셰이더 live_tone.frag 와 같은 식). 시험이 셰이더 그림과 대조한다.
({double r, double g, double b}) finishOf(({double r, double g, double b}) c, Finish f) {
  var out = c;
  if (f.curve case final t?) {
    out = (r: _curveAt(t, 0, out.r), g: _curveAt(t, 1, out.g), b: _curveAt(t, 2, out.b));
  }
  if (f.hsl case final h?) out = hslOf(out, h);
  return out;
}

/// 톤 계산 (셰이더 live_tone.frag 와 같은 식, 0~1 sRGB). 시험이 셰이더 그림과 이 값을 대조한다.
/// [detail] = 피부 보정 전 원본에서 잰 '가운데 밝기 − 이웃 4칸([sharpenRadius] 거리) 평균 밝기' (또렷하게에만, [sharpenDetail]).
/// 안개 걷기·또렷하게는 살색(흐린 그림으로 잰 [warmSkinWeight])에선 덜 ([hazeSkinGuard]·[sharpenSkinGuard]) — 얼굴을 진하게·거칠게 만들지 않게.
({double r, double g, double b}) toneOf(
  double r,
  double g,
  double b,
  ({double r, double g, double b}) blur,
  Tone t, {
  double detail = 0,
}) {
  final skin = (t.dehaze != 0 || t.sharpen > 0) ? warmSkinWeight(blur) : 0.0;
  double luma(double r, double g, double b) => 0.2126 * r + 0.7152 * g + 0.0722 * b;
  var (r0, g0, b0) = (r, g, b);
  if (t.dehaze != 0) {
    final lb = luma(blur.r, blur.g, blur.b);
    final where = t.dehaze > 0 ? smoothstep(0.1, 0.7, lb) : 0.5 + 0.5 * lb;
    final h = (t.dehaze * hazeMax * where * (1 - hazeSkinGuard * skin)).clamp(-hazeMax, hazeMax);
    double lift(double c) => hazeAir + (c - hazeAir) / (1 - h);
    final (jr, jg, jb) = (lift(r0), lift(g0), lift(b0));
    final lj = luma(jr, jg, jb);
    final k = 1 + hazeSat * h;
    (r0, g0, b0) = (
      (lj + (jr - lj) * k).clamp(0.0, 1.0),
      (lj + (jg - lj) * k).clamp(0.0, 1.0),
      (lj + (jb - lj) * k).clamp(0.0, 1.0),
    );
  }
  final l = luma(r0, g0, b0);
  double step(double c, double bc) {
    final v = c + t.highlights * 0.35 * l * l + t.shadows * 0.35 * (1 - l) * (1 - l);
    final mid = 1 - (l * 2 - 1).abs();
    final vb = bc;
    return (v + (v - vb) * t.clarity * 1.2 * mid).clamp(0.0, 1.0);
  }

  // 선명도는 '이미 하이라이트·그림자를 더한 값 − 흐린 값'.
  var cr = step(r0, blur.r);
  var cg = step(g0, blur.g);
  var cb = step(b0, blur.b);
  final lc = luma(cr, cg, cb);
  final sat = math.max(cr, math.max(cg, cb)) - math.min(cr, math.min(cg, cb));
  final k = 1 + t.vibrance * (1 - sat);
  cr = (lc + (cr - lc) * k).clamp(0.0, 1.0);
  cg = (lc + (cg - lc) * k).clamp(0.0, 1.0);
  cb = (lc + (cb - lc) * k).clamp(0.0, 1.0);
  if (t.sharpen > 0) {
    final m = detail.abs() <= sharpenThreshold
        ? 0.0
        : (detail.sign * (detail.abs() - sharpenThreshold)).clamp(-sharpenCap, sharpenCap);
    final add = m * t.sharpen * sharpenGain * (1 - sharpenSkinGuard * skin);
    cr = (cr + add).clamp(0.0, 1.0);
    cg = (cg + add).clamp(0.0, 1.0);
    cb = (cb + add).clamp(0.0, 1.0);
  }
  return (r: cr, g: cg, b: cb);
}

/// 원근·다리 길이 도구 (live_bend.dart).
const perspectiveTool = 'edit.perspective';
const legsTool = 'body.legs';

/// 실시간 렌더러가 그릴 수 있는 도구와 값.
const Set<String> liveTools = {
  ...reshapeTools,
  pushTool,
  'beauty.auto',
  'adjust.auto',
  'adjust.basic',
  'adjust.curve',
  'adjust.hsl',
  'filter.lut',
  'edit.rotate',
  perspectiveTool,
  legsTool,
  ...personTools,
  ...partTools,
  'edit.crop',
  'skin.smooth',
  'skin.tone',
  'skin.shine',
  'skin.detail',
  'skin.blemish.auto',
  'skin.blemish.manual',
  'skin.wrinkle',
  'skin.redness',
  'effect.grain',
  'effect.vignette',
  'effect.sparkle',
  'effect.film',
  'effect.bloom',
  'effect.flash',
  'effect.soft',
  'overlay.datestamp',
  textTool,
  stickerTool,
  frameTool,
  mosaicTool,
  drawTool,
  ...makeupTools,
};

bool liveSupportsTool(ToolDef t) => liveTools.contains(t.id);

bool liveSupportsParam(ToolDef t, String param) =>
    t.id != 'adjust.basic' || liveAdjustParams.contains(param);

/// 5×4 색 행렬 (Flutter ColorFilter.matrix 형식, 더하는 값은 0~255).
typedef ColorMatrix = List<double>;

const ColorMatrix identityMatrix = [
  1, 0, 0, 0, 0, //
  0, 1, 0, 0, 0, //
  0, 0, 1, 0, 0, //
  0, 0, 0, 1, 0, //
];

/// a 다음 b (b·a).
ColorMatrix composeMatrix(ColorMatrix a, ColorMatrix b) {
  final out = List<double>.filled(20, 0);
  for (var r = 0; r < 4; r++) {
    for (var c = 0; c < 5; c++) {
      var v = c == 4 ? b[r * 5 + 4] : 0.0;
      for (var k = 0; k < 4; k++) {
        v += b[r * 5 + k] * (c == 4 ? a[k * 5 + 4] : a[k * 5 + c]);
      }
      out[r * 5 + c] = v;
    }
  }
  return out;
}

ColorMatrix _scale(double k, [double offset = 0]) => [
  k, 0, 0, 0, offset, //
  0, k, 0, 0, offset, //
  0, 0, k, 0, offset, //
  0, 0, 0, 1, 0, //
];

/// adjust.basic 값(-50~50, fade 0~100) → 색 행렬. 순서: 노출 → 대비 → 밝기 → 채도 → 색온도·색조 → 흐리게.
ColorMatrix adjustMatrix(Map<String, Object?> params) {
  double v(String k) => ((params[k] as num?) ?? 0).toDouble();
  var m = identityMatrix;
  final exposure = v('exposure');
  if (exposure != 0) m = composeMatrix(m, _scale(math.pow(2, exposure / 50).toDouble()));
  final contrast = v('contrast');
  if (contrast != 0) {
    final k = 1 + contrast / 50 * 0.6;
    m = composeMatrix(m, _scale(k, 127.5 * (1 - k)));
  }
  final brightness = v('brightness');
  if (brightness != 0) m = composeMatrix(m, _scale(1, brightness / 50 * 0.25 * 255));
  final saturation = v('saturation');
  if (saturation != 0) {
    final s = 1 + saturation / 50;
    const lr = 0.2126;
    const lg = 0.7152;
    const lb = 0.0722;
    m = composeMatrix(m, [
      lr * (1 - s) + s, lg * (1 - s), lb * (1 - s), 0, 0, //
      lr * (1 - s), lg * (1 - s) + s, lb * (1 - s), 0, 0, //
      lr * (1 - s), lg * (1 - s), lb * (1 - s) + s, 0, 0, //
      0, 0, 0, 1, 0, //
    ]);
  }
  final temperature = v('temperature');
  final tint = v('tint');
  if (temperature != 0 || tint != 0) {
    final t = temperature / 50 * 20;
    final g = -tint / 50 * 15;
    m = composeMatrix(m, [
      1, 0, 0, 0, t, //
      0, 1, 0, 0, g, //
      0, 0, 1, 0, -t, //
      0, 0, 0, 1, 0, //
    ]);
  }
  final fade = v('fade');
  if (fade > 0) {
    final f = fade / 100 * 0.25;
    m = composeMatrix(m, _scale(1 - f, f * 255));
  }
  return m;
}

/// 배경 흐림·부분 보정 값 → 그리는 값. 부분 보정의 대비·채도·색온도는 조정(adjust.basic)과 같은 행렬 식, 옷 색상은 색상 돌리기.
Depth depthOf({Map<String, Object?>? blur, Map<String, Object?>? region}) {
  double v(Map<String, Object?>? m, String k) => ((m?[k] as num?) ?? 0).toDouble();
  RegionLook look(Region r) {
    double at(String value) => v(region, regionParam(r, value)).clamp(-50, 50).toDouble();
    var m = adjustMatrix({
      'contrast': at('Contrast'),
      'saturation': at('Saturation'),
      'temperature': at('Temperature'),
    });
    final hue = at('Hue');
    if (hue != 0) m = composeMatrix(m, hueMatrix(hue / 50 * regionHueMaxDeg));
    return RegionLook(light: at('Brightness') / 50, matrix: _isIdentity(m) ? null : m);
  }

  return Depth(
    blur: (v(blur, 'amount') / 100).clamp(0.0, 1.0),
    person: look(Region.person),
    hair: look(Region.hair),
    clothes: look(Region.clothes),
    background: look(Region.background),
  );
}

/// 부분 보정 색상 막대 끝에서 색을 몇 도까지 돌리나 (옷 색 바꾸기).
const regionHueMaxDeg = 180.0;

/// 밝기를 지키며 색상만 [deg] 도 돌리는 행렬 (W3C Filter Effects `hueRotate` 와 같은 식).
ColorMatrix hueMatrix(double deg) {
  final a = math.cos(deg * math.pi / 180);
  final b = math.sin(deg * math.pi / 180);
  return [
    0.213 + 0.787 * a - 0.213 * b,
    0.715 - 0.715 * a - 0.715 * b,
    0.072 - 0.072 * a + 0.928 * b,
    0,
    0, //
    0.213 - 0.213 * a + 0.143 * b,
    0.715 + 0.285 * a + 0.140 * b,
    0.072 - 0.072 * a - 0.283 * b,
    0,
    0, //
    0.213 - 0.213 * a - 0.787 * b,
    0.715 - 0.715 * a + 0.715 * b,
    0.072 + 0.928 * a + 0.072 * b,
    0,
    0, //
    0, 0, 0, 1, 0, //
  ];
}

bool _isIdentity(ColorMatrix m) {
  for (var i = 0; i < m.length; i++) {
    if (m[i] != identityMatrix[i]) return false;
  }
  return true;
}

/// 색 행렬을 픽셀 하나(0~255)에 적용 — 시험·내보내기 대조용.
List<int> applyMatrix(ColorMatrix m, int r, int g, int b) => [
  for (var row = 0; row < 3; row++)
    (m[row * 5] * r + m[row * 5 + 1] * g + m[row * 5 + 2] * b + m[row * 5 + 4]).round().clamp(
      0,
      255,
    ),
];

/// 계획에서 실시간 렌더러가 쓰는 값만 뽑은 것. 같은 계획이면 미리보기와 저장이 같은 그림이 된다.
class LiveRecipe {
  const new({
    this.filterId,
    this.filterAmount = 0,
    this.matrix = identityMatrix,
    this.angle = 0,
    this.flipH = false,
    this.flipV = false,
    this.bend = Bend.none,
    this.depth = Depth.none,
    this.tone = noTone,
    this.skin = noSkin,
    this.cropRect,
    this.cropAspect,
    this.reshape = noReshape,
    this.effects = noEffects,
    this.finish = noFinish,
    this.stamp,
    this.makeup = MakeupRecipe.none,
    this.heal = Heal.none,
    this.tints = const [],
    this.skinOwn = const Own(),
    this.reshapeOwn = const Own(),
    this.makeupOwn = const Own(),
    this.push = const [],
    this.decor = const [],
    this.mosaic = const [],
    this.draw = const [],
    this.frame,
  });

  /// [crop] 이 false 면 자르기를 빼고 만든다 (자르기 틀을 고르는 동안 전체 그림을 보여 줄 때).
  factory from(RenderPlan plan, {bool crop = true}) {
    String? filterId;
    var amount = 0.0;
    var matrix = identityMatrix;
    num angle = 0;
    var flipH = false;
    var flipV = false;
    var tone = noTone;
    Object? cropRect;
    String? cropAspect;
    Map<String, Object?>? legs;
    Map<String, Object?>? perspective;
    Map<String, Object?>? blur;
    final tints = <Tint>[];
    Map<String, Object?>? region;
    // 효과 도구가 직접 정한 값 (있으면 필터 기본 효과보다 먼저).
    Map<String, Object?>? grainOp;
    Map<String, Object?>? vignetteOp;
    Map<String, Object?>? sparkleOp;
    Map<String, Object?>? filmOp;
    Map<String, Object?>? bloomOp;
    Map<String, Object?>? flashOp;
    Map<String, Object?>? softOp;
    Uint8List? curve;
    List<double>? hsl;
    Stamp? stamp;
    double v01(Object? v) => (((v as num?) ?? 0) / 100).clamp(0.0, 1.0);
    for (final s in plan.steps) {
      switch (s.tool.id) {
        case 'adjust.basic':
          matrix = composeMatrix(matrix, adjustMatrix(s.params));
          double v(String k) => ((s.params[k] as num?) ?? 0) / 50;
          tone = (
            highlights: v('highlights'),
            shadows: v('shadows'),
            vibrance: v('vibrance'),
            clarity: v('clarity'),
            sharpen: (v('sharpen') / 2).clamp(0.0, 1.0),
            dehaze: v('dehaze'),
          );
        case 'filter.lut':
          final f = s.params['filter'];
          if (f is String && f.isNotEmpty) {
            filterId = f;
            amount = (((s.params['amount'] as num?) ?? 0) / 100).clamp(0.0, 1.0);
          }
        case 'edit.rotate':
          angle = cleanAngle((s.params['angle'] as num?) ?? 0);
          flipH = s.params['flipH'] == true;
          flipV = s.params['flipV'] == true;
        case neckTool:
          tints.add((key: neckTool, amount: v01(s.params['amount'])));
        case hairTool:
          final shade = s.params['shade'];
          if (shade is String && hairShades.containsKey(shade)) {
            tints.add((key: shade, amount: v01(s.params['amount'])));
          }
        case blurTool:
          blur = s.params;
        case regionTool:
          region = s.params;
        case legsTool:
          legs = s.params;
        case perspectiveTool:
          perspective = s.params;
        case 'adjust.curve':
          curve = Finish.curveBytes(s.params['curve']);
        case 'adjust.hsl':
          hsl = Finish.hslValues(s.params['hsl']);
        case 'effect.grain':
          grainOp = s.params;
        case 'effect.vignette':
          vignetteOp = s.params;
        case 'effect.sparkle':
          sparkleOp = s.params;
        case 'effect.film':
          filmOp = s.params;
        case 'effect.bloom':
          bloomOp = s.params;
        case 'effect.flash':
          flashOp = s.params;
        case 'effect.soft':
          softOp = s.params;
        case 'overlay.datestamp':
          final style = s.params['style'];
          final corner = s.params['corner'];
          stamp = (
            style: style is String && stampStyles.contains(style) ? style : 'digicam',
            corner: corner == 'bottom_left' ? 'bottom_left' : 'bottom_right',
          );
        case 'edit.crop' when crop:
          cropRect = s.params['rect'];
          final a = s.params['aspect'];
          cropAspect = a is String ? a : null;
      }
    }
    final skin = skinOfPlan(plan);
    final reshape = reshapeOf(plan);
    final makeup = makeupOf(plan);
    return LiveRecipe(
      filterId: filterId,
      filterAmount: amount,
      matrix: matrix,
      angle: angle,
      flipH: flipH,
      flipV: flipV,
      depth: depthOf(blur: blur, region: region),
      bend: Bend.of(legs: legs, perspective: perspective),
      tone: tone,
      skin: skin,
      cropRect: cropRect,
      cropAspect: cropAspect,
      reshape: reshape,
      effects: _effectsOf(
        filterId,
        amount,
        grainOp,
        vignetteOp,
        sparkleOp,
        filmOp,
        bloomOp,
        flashOp,
        softOp,
      ),
      finish: Finish(curve: curve, hsl: hsl),
      stamp: stamp,
      makeup: makeup,
      heal: healOf(plan),
      tints: [
        for (final t in tints)
          if (t.amount > 0) t,
      ],
      skinOwn: Own.read(plan, skin, (id) => skinOfPlan(plan, face: id)),
      reshapeOwn: Own.read(plan, reshape, (id) => reshapeOf(plan, face: id)),
      makeupOwn: Own.read(plan, makeup, (id) => makeupOf(plan, face: id)),
      push: pushStrokesOf(plan),
      decor: decorLayersOf(plan),
      mosaic: mosaicOf(plan),
      draw: drawOf(plan),
      // 자르는 동안에는 사진만 본다.
      frame: crop ? frameOf(plan) : null,
    );
  }

  /// 필터 하나만 건 효과 단계 값 (카메라 실시간 — 효과 도구 없이 필터 기본 효과만).
  static Effects effectsForFilter(String? filterId, double amount) =>
      _effectsOf(filterId, amount, null, null, null, null, null, null, null);

  /// 효과 단계 값: 필터가 정해 둔 기본 효과(filters.yaml effects)를 필터 강도에 맞춰 키우고 줄인다
  /// (기본 강도에서 정해 둔 값 그대로). 효과 도구를 쓰면 그 도구 값이 이긴다.
  static Effects _effectsOf(
    String? filterId,
    double amount,
    Map<String, Object?>? grainOp,
    Map<String, Object?>? vignetteOp,
    Map<String, Object?>? sparkleOp,
    Map<String, Object?>? filmOp,
    Map<String, Object?>? bloomOp,
    Map<String, Object?>? flashOp,
    Map<String, Object?>? softOp,
  ) {
    final def = FilterShelf.byId(filterId);
    final k = def == null || def.rearIntensity == 0 ? 0.0 : amount / (def.rearIntensity / 100);
    double fx(String key) => ((def?.effects[key] ?? 0) / 100 * k).clamp(0.0, 1.0);
    double p(Map<String, Object?> m, String key, num fallback) =>
        ((m[key] as num?) ?? fallback).toDouble();
    return (
      grain: grainOp != null ? p(grainOp, 'amount', 0) / 100 : fx('grain'),
      grainSize: grainOp != null ? p(grainOp, 'size', 30) / 100 : 0.3,
      grainColor: grainOp != null ? p(grainOp, 'chroma', 0) / 100 : fx('chroma'),
      vignette: vignetteOp != null ? p(vignetteOp, 'amount', 0) / 50 : fx('vignette'),
      halation: filmOp != null ? p(filmOp, 'halation', 0) / 100 : fx('halation'),
      sparkle: sparkleOp != null ? p(sparkleOp, 'amount', 45) / 100 : fx('sparkle'),
      sparkleSize: sparkleOp != null ? p(sparkleOp, 'size', 40) / 100 : 0.4,
      sparkleStyle: (sparkleOp?['style'] as String?) ?? def?.sparkleStyle ?? 'star',
      sparkleSource: (sparkleOp?['source'] as String?) ?? def?.sparkleSource ?? 'highlights',
      leak: (filmOp?['leak'] as String?) ?? 'none',
      dust: filmOp != null ? p(filmOp, 'dust', 0) / 100 : fx('dust'),
      bloom: bloomOp != null ? p(bloomOp, 'amount', 40) / 100 : fx('bloom'),
      bloomSize: bloomOp != null ? p(bloomOp, 'size', 50) / 100 : 0.5,
      flash: flashOp != null ? p(flashOp, 'amount', 60) / 100 : fx('flash'),
      soft: softOp != null ? p(softOp, 'amount', 40) / 100 : fx('soft'),
      softSize: softOp != null ? p(softOp, 'size', 30) / 100 : 0.3,
    );
  }

  final String? filterId;
  final double filterAmount;
  final ColorMatrix matrix;

  /// 0~359 (시계 방향).
  final num angle;
  final bool flipH;
  final bool flipV;

  /// 다리 길이·원근 (돌리기보다 앞, live_bend.dart).
  final Bend bend;

  /// 배경 흐림·인물/배경 밝기 (화장 다음, 효과 앞, live_person.dart).
  final Depth depth;

  /// 톤 단계 (하이라이트·그림자·생동감·선명도).
  final Tone tone;

  /// 피부 보정 단계.
  final Skin skin;

  /// 곡선·색상별 조정 (톤 셰이더 맨 끝).
  final Finish finish;

  /// 날짜 도장 (꾸미기 단계, live_stamp.dart). null = 없음.
  final Stamp? stamp;

  /// 화장 단계 (ADR 0035). 얼굴을 못 찾은 사진이면 그리지 않는다.
  final MakeupRecipe makeup;

  /// 잡티 지우기 (원본 단계, live_heal.dart). 필터·얼굴형보다 먼저 원본에서 지운다.
  final Heal heal;

  /// 머리 염색·목 톤 (원본 바로 다음, live_tint.dart).
  final List<Tint> tints;

  /// 얼굴마다 따로 정한 값 (ADR 0037). 비어 있으면 모든 얼굴이 위 값을 쓴다.
  final Own<Skin> skinOwn;
  final Own<Reshape> reshapeOwn;
  final Own<MakeupRecipe> makeupOwn;

  /// 손으로 다듬은 획들 (push_field.dart). 얼굴형 다음, 톤 앞.
  final List<PushStroke> push;

  /// 사진 위에 얹은 글자·스티커, 아래에서 위 순서 (live_decor.dart).
  final List<Placed> decor;

  /// 모자이크 획 (live_mosaic.dart). 효과까지 끝난 사진 위, 글자·스티커 아래.
  final List<MosaicStroke> mosaic;

  /// 손으로 그린 획 (live_draw.dart). 날짜 위, 프레임·글자·스티커 아래.
  final List<DrawStroke> draw;

  /// 사진 바깥에 두르는 틀. null = 없음.
  final Frame? frame;

  bool get _hasSkin => skin != noSkin || !skinOwn.isEmpty;

  /// 화장을 그릴 게 있는가 (어느 얼굴이든).
  bool get hasMakeup => !makeup.isEmpty || makeupOwn.by.values.any((m) => !m.isEmpty);

  /// 셰이더 단계(피부·톤·곡선·색상별)가 있는가.
  bool get hasTone => tone != noTone || _hasSkin || finish.active;

  /// 셰이더에 흐린 그림이 필요한가 (선명도·안개 걷기, 피부 — 피부 판단을 흐린 그림으로 한다).
  bool get needsBlur => tone.clarity != 0 || tone.dehaze != 0 || _hasSkin;

  /// 자르기 저장 값 그대로 (`{x, y, w, h}` 또는 null). 실제 칸은 [cropFor].
  final Object? cropRect;

  /// 자르기 비율 선택지 (`free`, `r4_5` …).
  final String? cropAspect;

  /// 얼굴형 값 (얼굴을 찾은 사진에서만 그린다 — face_warp.dart).
  final Reshape reshape;

  /// 효과 단계 (빛번짐·비네트·그레인·반짝이, live_effects.dart).
  final Effects effects;

  /// 원본 그림 0~1 자리 → 결과 칸 [out] 의 자리 (돌리기·뒤집기·자르기 반영, live_photo.dart paintRecipe 와 같은 계산).
  Offset baseToOut(int baseW, int baseH, Size out, double x, double y) {
    final rot = rotatedSize(baseW, baseH);
    final crop = cropFor(rot.w, rot.h);
    final fullW = out.width / crop.w;
    final fullH = out.height / crop.h;
    final w = swapsSides ? fullH : fullW;
    final h = swapsSides ? fullW : fullH;
    final cover = tiltCover(w, h, splitAngle(angle).tilt);
    final at = bend.forward(x, y);
    var px = (at.dx - 0.5) * w * cover;
    var py = (at.dy - 0.5) * h * cover;
    if (flipH) px = -px;
    if (flipV) py = -py;
    final rad = angle * math.pi / 180;
    final rx = px * math.cos(rad) - py * math.sin(rad);
    final ry = px * math.sin(rad) + py * math.cos(rad);
    return Offset(rx + fullW / 2 - crop.x * fullW, ry + fullH / 2 - crop.y * fullH);
  }

  /// [baseToOut] 의 거꾸로: 결과 칸 [out] 의 자리 → 원본 그림 0~1 자리 (붓으로 누른 곳을 원본에 적을 때).
  Offset outToBase(int baseW, int baseH, Size out, Offset p) {
    final rot = rotatedSize(baseW, baseH);
    final crop = cropFor(rot.w, rot.h);
    final fullW = out.width / crop.w;
    final fullH = out.height / crop.h;
    final w = swapsSides ? fullH : fullW;
    final h = swapsSides ? fullW : fullH;
    final cover = tiltCover(w, h, splitAngle(angle).tilt);
    final rx = p.dx - fullW / 2 + crop.x * fullW;
    final ry = p.dy - fullH / 2 + crop.y * fullH;
    final rad = angle * math.pi / 180;
    var px = rx * math.cos(rad) + ry * math.sin(rad);
    var py = -rx * math.sin(rad) + ry * math.cos(rad);
    if (flipH) px = -px;
    if (flipV) py = -py;
    return bend.back(px / (w * cover) + 0.5, py / (h * cover) + 0.5);
  }

  /// 90°·270° 로 돌렸으면 가로세로가 바뀐다 (거기서 조금 더 기울여도 그대로).
  bool get swapsSides => splitAngle(angle).quarter.isOdd;

  /// 펴고 돌린 뒤(자르기 전) 그림 크기. 다리를 늘리면 그만큼 길어진다.
  ({int w, int h}) rotatedSize(int baseW, int baseH) {
    final tall = bend.stretches ? (baseH * bend.grow).round() : baseH;
    return swapsSides ? (w: tall, h: baseW) : (w: baseW, h: tall);
  }

  /// 실제로 자를 칸 (edit_core [resolveCrop] — 엔진과 같은 계산).
  CropRect cropFor(num width, num height) => resolveCrop(
    width: width.toDouble(),
    height: height.toDouble(),
    rect: cropRect,
    aspect: cropAspect,
  );

  /// 결과 그림 크기: 돌리고 자른 뒤.
  ({int w, int h}) outputSize(int baseW, int baseH) {
    final r = rotatedSize(baseW, baseH);
    return cropFor(r.w, r.h).pixelSize(r.w, r.h);
  }
}

/// 계획에서 피부 값. [face] 면 그 얼굴에 보이는 값 (모두 + 그 얼굴에만 건 것, ADR 0037).
Skin skinOfPlan(RenderPlan plan, {int? face}) {
  var skin = noSkin;
  for (final s in plan.stepsFor(face)) {
    switch (s.tool.id) {
      case 'beauty.auto':
        // 원탭 보정 = 피부 값 묶음 × 세기 (live_heal.dart beautyAuto). 단계 안 순서상 먼저라 부위 도구가 덮어쓴다.
        final k = _unit(s.params['amount']);
        skin = (
          smooth: beautyAuto.smooth * k,
          texture: beautyAuto.texture,
          warmth: 0,
          brightness: beautyAuto.brightness * k,
          shine: beautyAuto.shine * k,
          detail: beautyAuto.detail * k,
        );
      case 'skin.smooth':
        skin = (
          smooth: _unit(s.params['amount']),
          texture: _unit(s.params['texture']),
          warmth: skin.warmth,
          brightness: skin.brightness,
          shine: skin.shine,
          detail: skin.detail,
        );
      case 'skin.tone':
        skin = (
          smooth: skin.smooth,
          texture: skin.texture,
          warmth: _half(s.params['warmth']),
          brightness: _half(s.params['brightness']),
          shine: skin.shine,
          detail: skin.detail,
        );
      case 'skin.shine':
        skin = (
          smooth: skin.smooth,
          texture: skin.texture,
          warmth: skin.warmth,
          brightness: skin.brightness,
          shine: _unit(s.params['amount']),
          detail: skin.detail,
        );
      case 'skin.detail':
        skin = (
          smooth: skin.smooth,
          texture: skin.texture,
          warmth: skin.warmth,
          brightness: skin.brightness,
          shine: skin.shine,
          detail: _unit(s.params['amount']),
        );
    }
  }
  return skin;
}

double _unit(Object? v) => (((v as num?) ?? 0) / 100).clamp(0.0, 1.0);

double _half(Object? v) => (((v as num?) ?? 0) / 50).clamp(-1.0, 1.0);
