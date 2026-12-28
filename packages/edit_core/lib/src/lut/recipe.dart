import 'dart:math' as math;

import 'package:edit_core/src/lut/color.dart';
import 'package:edit_core/src/lut/lut3d.dart';

/// 필터 레시피: 색 연산 목록을 순서대로 적용해 LUT 를 굽는다 (설계서 19.3).
///
/// 원본은 design/filters/{id}.yaml. 디자이너가 Lightroom·Resolve 에서 만든 .cube 를 쓸 때는
/// `bc_tool lut import` 를 쓰고 레시피는 두지 않는다.
///
/// 연산 (모두 감마 sRGB 0~1 기준, 값 범위는 [RecipeError] 로 검사). 연산 뒤 색역 밖이면 채널별로 자르지 않고
/// gamutClip(색상·밝기 유지, 채도만 줄임)으로 넣는다:
///   exposure: 스톱 (-1~1, 선형광에서)
///   white_balance: {temperature: -1~1, tint: -1~1}
///   contrast: -0.6~0.6 (양 끝은 고정된 S 커브)
///   highlights / shadows: -1~1
///   fade: 0~0.15 (검정 띄우기)
///   saturation / vibrance: -1~1 (OkLCh 채도 곱 — 밝기·색상 유지)
///   split_tone: {shadow_hue, shadow_sat, highlight_hue, highlight_sat}  hue 0~360, sat 0~0.3
///   hsl: [{hue, width, hue_shift, sat, light}]  HSV 색상 각도 기준 선택 보정
///   mono: {r, g, b}  흑백 혼합 가중치 (합 1)
///
/// 피부 보호는 레시피가 아니라 ssot/filters.yaml 의 skin_protect 로 정한다 ([protectSkin] 을 엔진이 픽셀마다 적용).
class Recipe {
  new(this.id, this.ops);

  factory parse(String id, Map<String, Object?> y) {
    final ops = <RecipeOp>[];
    for (final raw in (y['ops'] as List<Object?>? ?? const [])) {
      if (raw is! Map<String, Object?> || raw.length != 1) {
        throw RecipeError(id, 'ops 의 각 항목은 {이름: 값} 하나여야 해요');
      }
      final e = raw.entries.single;
      if (e.key == 'skin_protect') {
        throw RecipeError(id, 'skin_protect 는 ssot/filters.yaml 의 필터 필드예요');
      }
      ops.add(RecipeOp.parse(id, e.key, e.value));
    }
    return Recipe(id, ops);
  }

  final String id;
  final List<RecipeOp> ops;

  /// 연산마다 채널별로 자르지 않고 [gamutClip] 으로 색역 안에 넣는다 (밝기·색상 유지, 채도만 줄임).
  /// [guard] 가 있으면 마지막에 하이라이트·검정 보호를 굽는다 ([toneGuard]).
  Rgb apply(Rgb input, {ToneGuard? guard}) {
    var c = _run(input);
    if (!_mono) c = shadowTintGuard(input, c, _run);
    return guard == null ? c : toneGuard(input, c, guard);
  }

  Rgb _run(Rgb input) {
    var c = input;
    for (final op in ops) {
      c = gamutClip(op.apply(c));
    }
    return c;
  }

  /// 흑백은 화면 전체가 한 색으로 물들어 얼룩질 것이 없다 → 어두운 곳 물 천장을 두지 않는다.
  late final bool _mono = ops.any((o) => o.name == 'mono');

  Lut3D bake(int size, {ToneGuard? guard}) => Lut3D.generate(size, (c) => apply(c, guard: guard));
}

class RecipeError implements Exception {
  new(this.id, this.message);

  final String id;
  final String message;

  @override
  String toString() => 'design/filters/$id.yaml: $message';
}

double _num(String id, String key, Object? v, double min, double max) {
  if (v is! num) throw RecipeError(id, '$key 는 숫자여야 해요');
  final d = v.toDouble();
  if (d < min || d > max) throw RecipeError(id, '$key=$d 는 $min~$max 범위 밖이에요');
  return d;
}

Map<String, Object?> _map(String id, String key, Object? v) {
  if (v is! Map<String, Object?>) throw RecipeError(id, '$key 는 맵이어야 해요');
  return v;
}

Rgb _hueRgb(double hue) {
  final h = (hue % 360) / 60;
  final x = 1 - (h % 2 - 1).abs();
  final (r, g, b) = switch (h.floor()) {
    0 => (1.0, x, 0.0),
    1 => (x, 1.0, 0.0),
    2 => (0.0, 1.0, x),
    3 => (0.0, x, 1.0),
    4 => (x, 0.0, 1.0),
    _ => (1.0, 0.0, x),
  };
  return (r: r, g: g, b: b);
}

/// OkLCh → sRGB, 자르지 않는다 (Recipe.apply 가 gamutClip 으로 넣는다).
Rgb _okLchUnclamped(OkLch v) {
  final hr = v.h * math.pi / 180;
  final a = v.c * math.cos(hr);
  final b = v.c * math.sin(hr);
  final l = math.pow(v.l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final m = math.pow(v.l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final s = math.pow(v.l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return toSrgbUnclamped((
    r: 4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
    g: -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
    b: -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s,
  ));
}

double _srgbLuma(Rgb c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

Rgb _hsvToRgb(double h, double s, double v) {
  final base = _hueRgb(h);
  return (r: v * (1 - s + s * base.r), g: v * (1 - s + s * base.g), b: v * (1 - s + s * base.b));
}

/// 레시피 연산 하나.
class RecipeOp {
  new(this.name, this.apply);

  factory parse(String id, String name, Object? v) {
    switch (name) {
      case 'exposure':
        final stops = _num(id, name, v, -1, 1);
        final k = math.pow(2, stops).toDouble();
        return RecipeOp(name, (c) {
          final l = toLinear(c);
          return toSrgbUnclamped((r: l.r * k, g: l.g * k, b: l.b * k));
        });
      case 'white_balance':
        final m = _map(id, name, v);
        final t = _num(id, '$name.temperature', m['temperature'] ?? 0, -1, 1);
        final tint = _num(id, '$name.tint', m['tint'] ?? 0, -1, 1);
        final mr = (1 + 0.18 * t) * (1 + 0.06 * tint);
        final mg = 1 - 0.10 * tint;
        final mb = (1 - 0.18 * t) * (1 + 0.06 * tint);
        return RecipeOp(name, (c) {
          final l = toLinear(c);
          final o = (r: l.r * mr, g: l.g * mg, b: l.b * mb);
          final before = luma(l);
          final after = luma(o);
          final k = after <= 0 ? 1.0 : before / after; // 밝기는 유지
          return toSrgbUnclamped((r: o.r * k, g: o.g * k, b: o.b * k));
        });
      case 'contrast':
        final k = _num(id, name, v, -0.6, 0.6);
        double f(double x) => x - k * math.sin(2 * math.pi * x) / (2 * math.pi);
        return RecipeOp(name, (c) => (r: f(c.r), g: f(c.g), b: f(c.b)));
      case 'highlights':
        final h = _num(id, name, v, -1, 1);
        double f(double x) => x + h * 0.25 * smoothstep(0.4, 1, x);
        return RecipeOp(name, (c) => (r: f(c.r), g: f(c.g), b: f(c.b)));
      case 'shadows':
        final s = _num(id, name, v, -1, 1);
        double f(double x) => x + s * 0.2 * (1 - smoothstep(0, 0.6, x)) * smoothstep(-0.2, 0.25, x);
        return RecipeOp(name, (c) => (r: f(c.r), g: f(c.g), b: f(c.b)));
      case 'fade':
        final a = _num(id, name, v, 0, 0.15);
        return RecipeOp(
          name,
          (c) => (r: a + c.r * (1 - a), g: a + c.g * (1 - a), b: a + c.b * (1 - a)),
        );
      case 'saturation':
        // OkLCh 채도를 곱한다 — 밝기·색상은 그대로 (선형광 RGB 에서 늘리면 진한 파랑이 10° 넘게 돈다).
        // 색역 밖으로 나가면 Recipe.apply 의 gamutClip 이 채도만 줄여 넣는다.
        final s = _num(id, name, v, -1, 1);
        return RecipeOp(name, (c) {
          final o = srgbToOkLch(c);
          return _okLchUnclamped((l: o.l, c: o.c * (1 + s), h: o.h));
        });
      case 'vibrance':
        // 채도가 낮은 색일수록 더 (이미 진한 색은 덜) — 같은 OkLCh 채도 곱.
        final s = _num(id, name, v, -1, 1);
        return RecipeOp(name, (c) {
          final k = 1 + s * (1 - rgbToHsv(c).s);
          final o = srgbToOkLch(c);
          return _okLchUnclamped((l: o.l, c: o.c * k, h: o.h));
        });
      case 'split_tone':
        final m = _map(id, name, v);
        final sh = _hueRgb(_num(id, '$name.shadow_hue', m['shadow_hue'] ?? 0, 0, 360));
        final ss = _num(id, '$name.shadow_sat', m['shadow_sat'] ?? 0, 0, 0.3);
        final hh = _hueRgb(_num(id, '$name.highlight_hue', m['highlight_hue'] ?? 0, 0, 360));
        final hs = _num(id, '$name.highlight_sat', m['highlight_sat'] ?? 0, 0, 0.3);
        final shY = _srgbLuma(sh);
        final hhY = _srgbLuma(hh);
        return RecipeOp(name, (c) {
          final y = _srgbLuma(c);
          final ws = ss * math.pow(1 - y, 2);
          final wh = hs * y * y;
          return (
            r: c.r + ws * (sh.r - shY) + wh * (hh.r - hhY),
            g: c.g + ws * (sh.g - shY) + wh * (hh.g - hhY),
            b: c.b + ws * (sh.b - shY) + wh * (hh.b - hhY),
          );
        });
      case 'hsl':
        if (v is! List<Object?>) throw RecipeError(id, 'hsl 은 목록이어야 해요');
        final bands = [
          for (final raw in v)
            if (_map(id, name, raw) case final b)
              (
                hue: _num(id, 'hsl.hue', b['hue'], 0, 360),
                width: _num(id, 'hsl.width', b['width'] ?? 40, 10, 120),
                shift: _num(id, 'hsl.hue_shift', b['hue_shift'] ?? 0, -30, 30),
                sat: _num(id, 'hsl.sat', b['sat'] ?? 0, -1, 1),
                light: _num(id, 'hsl.light', b['light'] ?? 0, -0.5, 0.5),
              ),
        ];
        return RecipeOp(name, (c) {
          final hsv = rgbToHsv(c);
          var h = hsv.h;
          var s = hsv.s;
          var val = hsv.v;
          for (final band in bands) {
            final d = hueDelta(band.hue, hsv.h).abs();
            final w =
                (1 - smoothstep(band.width * 0.5, band.width, d)) * smoothstep(0.02, 0.15, hsv.s);
            if (w <= 0) continue;
            h += band.shift * w;
            s *= 1 + band.sat * w;
            val *= 1 + band.light * w;
          }
          return _hsvToRgb(h, s.clamp(0.0, 1.0), val.clamp(0.0, 1.0));
        });
      case 'mono':
        final m = _map(id, name, v);
        final wr = _num(id, '$name.r', m['r'], -0.5, 1.5);
        final wg = _num(id, '$name.g', m['g'], -0.5, 1.5);
        final wb = _num(id, '$name.b', m['b'], -0.5, 1.5);
        if ((wr + wg + wb - 1).abs() > 0.01) throw RecipeError(id, 'mono 가중치 합은 1 이어야 해요');
        return RecipeOp(name, (c) {
          final g = wr * c.r + wg * c.g + wb * c.b;
          return (r: g, g: g, b: g);
        });
      default:
        throw RecipeError(id, '모르는 연산 $name');
    }
  }

  final String name;
  final Rgb Function(Rgb) apply;
}

/// 피부 보호 (ADR 0021): 필터가 피부의 색상·채도를 바꾸는 양에 '부드러운 상한'을 둔다. 밝기는 필터 결과 그대로.
/// 작은 변화는 거의 그대로 두고(얼굴도 장면 빛을 조금 따라간다), 큰 변화만 색상 [skinHueCapDeg]°·채도
/// [skinChromaCapRatio] 비율 근처에서 멈춘다. 예전 '원래 색으로 되돌리기'는 장면만 바뀌고 얼굴만 원래 색이라
/// 오려 붙인 것처럼 보였다 (조사 docs/research/natural_filter_apply_2026-12-21.md 2.2·4.1).
/// 엔진 셰이더(filter.frag)·앱(live_color.dart)과 같은 식이다. 엔진은 피부 마스크 값 × amount 로 부른다.
/// 마스크가 없을 때(몸, 손)를 위해 색 범위 가중치도 함께 곱한다.
const skinHueCapDeg = 4.0;
const skinChromaCapRatio = 0.1;

/// x 가 작으면 거의 x, 크면 m 에 가까워지는 부드러운 상한.
double softCap(double x, double m) => x / math.sqrt(1 + (x / m) * (x / m));

Rgb protectSkin(Rgb input, Rgb output, double amount) {
  final hsv = rgbToHsv(input);
  // 연한 색(벽·흰 옷)일수록 색상 경계를 넓고 완만하게: 카메라 색 잡음이 경계를 넘나들며 얼룩이 커지지 않게 (ADR 0021 보탬).
  final pale = 1 - smoothstep(0.05, 0.18, hsv.s);
  final far = 180 - ((hsv.h - 30).abs() - 180).abs();
  final hueW = 1 - smoothstep(18 - 8 * pale, 28 + 42 * pale, far);
  final satW = smoothstep(0.015, 0.05, hsv.s) * (1 - smoothstep(0.7, 0.85, hsv.s));
  final valW = smoothstep(0.02, 0.06, hsv.v); // 어두운 피부(MST 8~10)도 똑같이 보호한다
  final w = hueW * satW * valW * amount;
  if (w <= 0) return output;
  final a = srgbToOkLch(input);
  final b = srgbToOkLch(output);
  final dh = hueDelta(a.h, b.h);
  final dc = b.c - a.c;
  final h2 = dh + (softCap(dh, skinHueCapDeg) - dh) * w;
  final cm = skinChromaCapRatio * math.max(a.c, 0.02);
  final c2 = dc + (softCap(dc, cm) - dc) * w;
  return clampRgb(okLchToSrgb((l: b.l, c: math.max(0, a.c + c2), h: a.h + h2)));
}

/// 어두운 곳이 물드는 양의 천장 (모든 필터에 굽는다, ADR 0021 보탬).
///
/// 남색·자주색 그림자 톤이 거의 까만 곳까지 그대로 얹히면, 피부 보호가 걸리는 갈색 머리·그늘진 얼굴은 갈색으로 남고
/// 바로 옆 회색 그늘만 물들어 어두운 방에서 색이 조각조각 갈라져 보였다 (오너 갤럭시, 2026-12-26).
/// '물드는 양' = 같은 밝기의 회색이 [run] 을 거쳐 얻는 색. 그만큼만 덜어 내므로 원래 있던 색(머리·옷)의 채도 연출은 그대로다.
Rgb shadowTintGuard(Rgb src, Rgb out, Rgb Function(Rgb) run) {
  final l = srgbToOkLab(src).l;
  if (l >= shadowTintFree) return out;
  final tint = srgbToOkLab(run(okLabToSrgb((l: l, a: 0, b: 0))));
  final amount = math.sqrt(tint.a * tint.a + tint.b * tint.b);
  if (amount < 1e-6) return out;
  final open = smoothstep(0.12, shadowTintFree, l);
  final most = shadowTintMax + (0.12 - shadowTintMax) * open * open;
  final drop = 1 - softCap(amount, most) / amount;
  final o = srgbToOkLab(out);
  return okLabToSrgb((l: o.l, a: o.a - tint.a * drop, b: o.b - tint.b * drop));
}

/// 거의 까만 곳에서 허락하는 물 (OkLab 채도. 0.008 ≈ 16/255 회색에서 빨강·파랑 차이 3).
const shadowTintMax = 0.008;

/// 이 밝기(OkLab L, ≈ 126/255 회색)부터는 필터 뜻대로 둔다.
const shadowTintFree = 0.6;

/// 하이라이트·검정 보호 (조사 docs/research/natural_filter_apply_2026-12-21.md 4.4).
/// 이미 밝은 곳은 더 밝히지 않고 색도 덜 바꾸고(흰 옷·하늘 날림 방지), 검정이 회색으로 뜨는 양에 상한을 둔다.
/// 원본과 필터 결과만의 식이라 LUT 에 구우면 런타임(앱·엔진) 식은 그대로다.
class ToneGuard {
  const new({this.hi = 1, this.hiColor = 0.5, this.blackMax = 0.17});

  /// 0~1. 밝은 곳(OkLab L 0.82 위)에서 더 밝아지는 양을 얼마나 막을지.
  final double hi;

  /// 0~1. 밝은 곳에서 색이 바뀌는 양을 얼마나 막을지.
  final double hiColor;

  /// 어두운 곳(L 0.2 아래)이 뜨는 양의 상한 (OkLab L). 0.17 ≈ sRGB 16/255 회색.
  final double blackMax;
}

Rgb toneGuard(Rgb src, Rgb out, ToneGuard g) {
  final s = srgbToOkLab(src);
  final o = srgbToOkLab(out);
  final room = 1 - smoothstep(0.82, 1, s.l);
  var l = o.l;
  if (l > s.l) l = s.l + (l - s.l) * (1 + (room - 1) * g.hi);
  final kc = 1 + (room - 1) * g.hiColor;
  final a = s.a + (o.a - s.a) * kc;
  final b = s.b + (o.b - s.b) * kc;
  final lift = math.max(l - s.l, 0) * (1 - smoothstep(0.05, 0.20, s.l));
  l -= math.max(lift - g.blackMax, 0);
  if ((l - o.l).abs() < 1e-9 && (a - o.a).abs() < 1e-9 && (b - o.b).abs() < 1e-9) return out;
  return okLabToSrgb((l: l, a: a, b: b));
}
