import 'dart:math' as math;

import 'package:bc_tool/src/lut/color.dart';
import 'package:bc_tool/src/lut/lut3d.dart';

/// 필터 레시피: 색 연산 목록을 순서대로 적용해 LUT 를 굽는다 (설계서 19.3).
///
/// 원본은 design/filters/{id}.yaml. 디자이너가 Lightroom·Resolve 에서 만든 .cube 를 쓸 때는
/// `bc_tool lut import` 를 쓰고 레시피는 두지 않는다.
///
/// 연산 (모두 감마 sRGB 0~1 기준, 값 범위는 [RecipeError] 로 검사):
///   exposure: 스톱 (-1~1, 선형광에서)
///   white_balance: {temperature: -1~1, tint: -1~1}
///   contrast: -0.6~0.6 (양 끝은 고정된 S 커브)
///   highlights / shadows: -1~1
///   fade: 0~0.15 (검정 띄우기)
///   saturation / vibrance: -1~1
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

  Rgb apply(Rgb input) {
    var c = input;
    for (final op in ops) {
      c = clampRgb(op.apply(c));
    }
    return c;
  }

  Lut3D bake(int size) => Lut3D.generate(size, apply);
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
          return toSrgb((r: l.r * k, g: l.g * k, b: l.b * k));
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
          return toSrgb((r: o.r * k, g: o.g * k, b: o.b * k));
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
        final s = _num(id, name, v, -1, 1);
        return RecipeOp(name, (c) {
          final l = toLinear(c);
          final y = luma(l);
          return toSrgb((
            r: y + (l.r - y) * (1 + s),
            g: y + (l.g - y) * (1 + s),
            b: y + (l.b - y) * (1 + s),
          ));
        });
      case 'vibrance':
        final s = _num(id, name, v, -1, 1);
        return RecipeOp(name, (c) {
          final sat = rgbToHsv(c).s;
          final k = 1 + s * (1 - sat);
          final l = toLinear(c);
          final y = luma(l);
          return toSrgb((r: y + (l.r - y) * k, g: y + (l.g - y) * k, b: y + (l.b - y) * k));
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

/// 피부 보호: 결과의 색상·채도(OkLCh)를 원래 피부 쪽으로 당기고 밝기는 필터 결과를 둔다.
/// 엔진 셰이더(skin_protect.glsl)와 같은 식이다. 엔진은 피부 마스크 값 × [amount] 로 부른다.
/// 마스크가 없을 때(몸, 손)를 위해 색 범위 가중치도 함께 곱한다.
Rgb protectSkin(Rgb input, Rgb output, double amount) {
  final hsv = rgbToHsv(input);
  final hueW = 1 - smoothstep(18, 28, (hsv.h - 30).abs());
  final satW = smoothstep(0.015, 0.05, hsv.s) * (1 - smoothstep(0.7, 0.85, hsv.s));
  final valW = smoothstep(0.02, 0.06, hsv.v); // 어두운 피부(MST 8~10)도 똑같이 보호한다
  final w = hueW * satW * valW * amount;
  if (w <= 0) return output;
  final a = srgbToOkLch(input);
  final b = srgbToOkLch(output);
  final dh = hueDelta(b.h, a.h);
  return clampRgb(okLchToSrgb((l: b.l, c: b.c + (a.c - b.c) * w, h: b.h + dh * w)));
}
