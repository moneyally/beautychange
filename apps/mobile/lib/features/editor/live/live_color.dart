import 'dart:math' as math;

/// 피부 보호 색 계산 — tool/lib/src/lut/color.dart · recipe.dart `protectSkin` 과 같은 식 (시험이 기준값 대조).
/// 실시간 렌더러는 얼굴 마스크가 없어 마스크 1 + 색 범위 가중치로 부른다 (recipe 주석의 '마스크가 없을 때').

typedef Rgb = ({double r, double g, double b});

double srgbToLinear(double c) =>
    c <= 0.04045 ? c / 12.92 : math.pow((c + 0.055) / 1.055, 2.4).toDouble();

double linearToSrgb(double c) {
  if (c <= 0) return 0;
  if (c >= 1) return 1;
  return c <= 0.0031308 ? c * 12.92 : 1.055 * math.pow(c, 1 / 2.4) - 0.055;
}

double smoothstep(double e0, double e1, double x) {
  final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

({double h, double s, double v}) rgbToHsv(Rgb c) {
  final mx = math.max(c.r, math.max(c.g, c.b));
  final mn = math.min(c.r, math.min(c.g, c.b));
  final d = mx - mn;
  var h = 0.0;
  if (d > 0) {
    if (mx == c.r) {
      h = 60 * (((c.g - c.b) / d) % 6);
    } else if (mx == c.g) {
      h = 60 * ((c.b - c.r) / d + 2);
    } else {
      h = 60 * ((c.r - c.g) / d + 4);
    }
  }
  if (h < 0) h += 360;
  return (h: h, s: mx == 0 ? 0 : d / mx, v: mx);
}

double hueDelta(double from, double to) {
  var d = to - from;
  while (d > 180) {
    d -= 360;
  }
  while (d < -180) {
    d += 360;
  }
  return d;
}

({double l, double c, double h}) srgbToOkLch(Rgb c) {
  final r = srgbToLinear(c.r);
  final g = srgbToLinear(c.g);
  final b = srgbToLinear(c.b);
  final l = math.pow(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b, 1 / 3);
  final m = math.pow(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b, 1 / 3);
  final s = math.pow(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b, 1 / 3);
  final okL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
  final okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  final okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  final h = math.atan2(okB, okA) * 180 / math.pi;
  return (l: okL, c: math.sqrt(okA * okA + okB * okB), h: h < 0 ? h + 360 : h);
}

Rgb okLchToSrgb(({double l, double c, double h}) v) {
  final hr = v.h * math.pi / 180;
  final a = v.c * math.cos(hr);
  final b = v.c * math.sin(hr);
  final l = math.pow(v.l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final m = math.pow(v.l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final s = math.pow(v.l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return (
    r: linearToSrgb(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
    g: linearToSrgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
    b: linearToSrgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s),
  );
}

Rgb _clamp(Rgb c) => (r: c.r.clamp(0.0, 1.0), g: c.g.clamp(0.0, 1.0), b: c.b.clamp(0.0, 1.0));

/// 피부색 가중치 0~1 (색상·채도·밝기 범위). 얼굴 마스크가 없을 때의 피부 판단 — 피부 보호·피부 보정이 같이 쓴다.
/// 셰이더 shaders/live_tone.frag `skinWeight` 와 같은 식.
double skinColorWeight(Rgb c) {
  final hsv = rgbToHsv(c);
  final hueW = 1 - smoothstep(18, 28, (hsv.h - 30).abs());
  final satW = smoothstep(0.015, 0.05, hsv.s) * (1 - smoothstep(0.7, 0.85, hsv.s));
  final valW = smoothstep(0.02, 0.06, hsv.v);
  return hueW * satW * valW;
}

/// 피부 보호 (ADR 0021): 필터가 피부 색상·채도를 바꾸는 양에 부드러운 상한 (밝기는 필터 결과).
/// 작은 변화는 그대로(얼굴도 장면 빛을 조금 따라간다), 큰 변화만 색상 4°·채도 10% 근처에서 멈춘다.
/// tool/lib/src/lut/recipe.dart `protectSkin`·엔진 filter.frag 와 같은 식 (시험이 값으로 대조).
const skinHueCapDeg = 4.0;
const skinChromaCapRatio = 0.1;

double _softCap(double x, double m) => x / math.sqrt(1 + (x / m) * (x / m));

Rgb protectSkin(Rgb input, Rgb output, double amount) {
  final w = skinColorWeight(input) * amount;
  if (w <= 0) return output;
  final a = srgbToOkLch(input);
  final b = srgbToOkLch(output);
  final dh = hueDelta(a.h, b.h);
  final dc = b.c - a.c;
  final h2 = dh + (_softCap(dh, skinHueCapDeg) - dh) * w;
  final cm = skinChromaCapRatio * math.max(a.c, 0.02);
  final c2 = dc + (_softCap(dc, cm) - dc) * w;
  return _clamp(okLchToSrgb((l: b.l, c: math.max(0, a.c + c2), h: a.h + h2)));
}
