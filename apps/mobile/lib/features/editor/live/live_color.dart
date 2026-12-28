import 'dart:math' as math;

/// 피부 보호 색 계산 — packages/edit_core/lib/src/lut/color.dart · recipe.dart `protectSkin` 과 같은 식 (시험이 기준값 대조).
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

/// 안개 걷기·또렷하게가 덜 걸 살색 가중치 0~1. [skinColorWeight] 보다 붉은 쪽(분홍빛 피부·입술, 색상 −20°~25°)을 넓게 보고,
/// 경계를 완만하게(22°→42°) 해서 노란 안개(색상 50° 넘음)에선 켜졌다 꺼졌다 하지 않는다 — 압축 네모가 얼룩으로 드러난다(실측 2026-12-28).
/// 셰이더 shaders/live_tone.frag `warmSkinWeight` 와 같은 식.
double warmSkinWeight(Rgb c) {
  final hsv = rgbToHsv(c);
  final d = ((hsv.h - 5 + 180) % 360 - 180).abs();
  final hueW = 1 - smoothstep(22, 42, d);
  final satW = smoothstep(0.04, 0.08, hsv.s) * (1 - smoothstep(0.55, 0.7, hsv.s));
  final valW = smoothstep(0.2, 0.3, hsv.v);
  return hueW * satW * valW;
}

/// 피부 보호 (ADR 0021): 필터가 피부 색상·채도를 바꾸는 양에 부드러운 상한 (밝기는 필터 결과).
/// 작은 변화는 그대로(얼굴도 장면 빛을 조금 따라간다), 큰 변화만 색상 4°·채도 10% 근처에서 멈춘다.
/// packages/edit_core/lib/src/lut/recipe.dart `protectSkin`·엔진 filter.frag 와 같은 식 (시험이 값으로 대조).
const skinHueCapDeg = 4.0;
const skinChromaCapRatio = 0.1;

double _softCap(double x, double m) => x / math.sqrt(1 + (x / m) * (x / m));

/// 피부 보호 가중치: [skinColorWeight] 에서 색상 경계만 다르다.
/// 연한 색(벽·흰 옷)일수록 색상 경계를 넓고 완만하게: 카메라 색 잡음이 경계를 넘나들며 얼룩이 커지지 않게 (ADR 0021 보탬).
double skinGuardWeight(Rgb c) {
  final hsv = rgbToHsv(c);
  final pale = 1 - smoothstep(0.05, 0.18, hsv.s);
  final far = 180 - ((hsv.h - 30).abs() - 180).abs();
  final hueW = 1 - smoothstep(18 - 8 * pale, 28 + 42 * pale, far);
  final satW = smoothstep(0.015, 0.05, hsv.s) * (1 - smoothstep(0.7, 0.85, hsv.s));
  final valW = smoothstep(0.02, 0.06, hsv.v);
  return hueW * satW * valW;
}

Rgb protectSkin(Rgb input, Rgb output, double amount) {
  final w = skinGuardWeight(input) * amount;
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

// ── 곡선·색상별 조정 (톤 셰이더 맨 끝 단계, shaders/live_tone.frag `finish` 와 같은 식) ──

/// 8색 띠 가운데 색상 (OkLCh 색상각, 도). 빨강·주황·노랑·초록·하늘·파랑·보라·분홍 (edit_core `Hsl8.bands` 순서).
const hslCenters = <double>[29, 60, 110, 142, 195, 264, 300, 328];

/// 값 100 일 때 색상을 돌리는 각도·밝기(OkLab L) 이동. 채도는 100 = 두 배, −100 = 무채색.
const hslHueDeg = 30.0;
const hslLum = 0.12;

double _wrap360(double a) => a % 360;
double _wrap180(double a) => _wrap360(a + 180) - 180;

/// 색상 [h] 에서 띠 [k] 의 가중치. 이웃 두 띠 사이를 부드럽게 나눠 합이 늘 1.
double hslBandWeight(double h, int k) {
  final c = hslCenters[k];
  final x = _wrap180(h - c);
  if (x < 0) return smoothstep(0, 1, 1 + x / _wrap360(c - hslCenters[(k + 7) % 8]));
  return 1 - smoothstep(0, 1, x / _wrap360(hslCenters[(k + 1) % 8] - c));
}

({double r, double g, double b}) _okLchToLinear(double l, double c, double h) {
  final hr = h * math.pi / 180;
  final a = c * math.cos(hr);
  final b = c * math.sin(hr);
  final lm = math.pow(l + 0.3963377774 * a + 0.2158037573 * b, 3).toDouble();
  final mm = math.pow(l - 0.1055613458 * a - 0.0638541728 * b, 3).toDouble();
  final sm = math.pow(l - 0.0894841775 * a - 1.2914855480 * b, 3).toDouble();
  return (
    r: 4.0767416621 * lm - 3.3077115913 * mm + 0.2309699292 * sm,
    g: -1.2684380046 * lm + 2.6097574011 * mm - 0.3413193965 * sm,
    b: -0.0041960863 * lm - 0.7034186147 * mm + 1.7076147010 * sm,
  );
}

bool _inGamut(({double r, double g, double b}) v) =>
    v.r >= -1e-4 && v.r <= 1.0001 && v.g >= -1e-4 && v.g <= 1.0001 && v.b >= -1e-4 && v.b <= 1.0001;

/// 색상별 조정 한 픽셀. [hsl] = 색상 8 · 채도 8 · 밝기 8 (각 -1~1). 무채색(회색·흰색)은 거의 안 바뀐다.
/// 결과가 화면 색 밖이면 채도를 반씩 5번까지 줄여 맞춘다 (밝기·색상은 지킴 — 셰이더와 같은 횟수).
Rgb hslOf(Rgb c, List<double> hsl) {
  final v = srgbToOkLch(c);
  if (v.c < 1e-6) return c;
  final g = smoothstep(0.02, 0.08, v.c);
  var dh = 0.0;
  var ds = 0.0;
  var dl = 0.0;
  for (var k = 0; k < 8; k++) {
    final w = hslBandWeight(v.h, k);
    dh += w * hsl[k];
    ds += w * hsl[8 + k];
    dl += w * hsl[16 + k];
  }
  final h = v.h + g * dh * hslHueDeg;
  final l = (v.l + g * dl * hslLum).clamp(0.0, 1.0);
  var ch = math.max<double>(0, v.c * (1 + g * ds));
  var lin = _okLchToLinear(l, ch, h);
  for (var i = 0; i < 5 && !_inGamut(lin); i++) {
    ch *= 0.5;
    lin = _okLchToLinear(l, ch, h);
  }
  return (r: linearToSrgb(lin.r), g: linearToSrgb(lin.g), b: linearToSrgb(lin.b));
}

/// 화면이 못 내는 색이면 밝기·색상은 두고 진하기만 줄인다.
Rgb okLabInGamut(double l, double a, double b) {
  final h = math.atan2(b, a) * 180 / math.pi;
  var c = math.sqrt(a * a + b * b);
  for (var i = 0; i < 12; i++) {
    final back = srgbToOkLch(okLchToSrgb((l: l, c: c, h: h)));
    if (c < 1e-4 || ((back.c - c).abs() < 0.004 && (back.l - l).abs() < 0.004)) break;
    c *= 0.88;
  }
  return okLchToSrgb((l: l, c: c, h: h));
}
