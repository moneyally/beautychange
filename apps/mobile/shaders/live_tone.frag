#version 460 core
// 실시간 렌더러 셰이더 단계 (ADR 0016): 피부 보정(매끈·피부톤·번들거림) → 안개 걷기 → 톤(하이라이트 · 그림자 · 선명도 · 생동감) → 또렷하게
// → 곡선 → 색상별 조정 (adjust.curve · adjust.hsl, live_math.dart `finishOf`).
// 입력은 sRGB 값 그대로. 수식은 lib/features/editor/live/live_math.dart `toneOf` 와 같아야 한다 (시험이 그림으로 대조).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// x = 하이라이트, y = 그림자, z = 생동감, w = 선명도 (각 -1~1).
uniform vec4 uTone;
// 피부: x = 매끈, y = 결 남기기, z = 따뜻함(-1~1), w = 밝기(-1~1).
uniform vec4 uSkin;
// 번들거림 줄이기 0~1.
uniform float uShine;
// 선명하게(결 살리기) 0~1.
uniform float uDetail;
// 또렷하게 0~1 · 안개 걷기 -1~1 (live_math.dart Tone.sharpen · Tone.dehaze).
uniform float uSharpen;
uniform float uDehaze;
// 곡선을 쓰면 1 (uCurve 를 읽는다), 색상별 조정을 쓰면 1.
uniform float uUseCurve;
uniform float uUseHsl;
// 색상별 조정: 8색 띠(빨강·주황·노랑·초록·하늘·파랑·보라·분홍)마다 색상·채도·밝기 (-1~1). 0 = 띠 0~3, 1 = 띠 4~7.
uniform vec4 uHue0;
uniform vec4 uHue1;
uniform vec4 uSat0;
uniform vec4 uSat1;
uniform vec4 uLum0;
uniform vec4 uLum1;
uniform sampler2D uImage;
// 선명도용 흐린 그림 (선명도 0 이면 uImage 와 같은 그림).
uniform sampler2D uBlur;
// 곡선 256×1 (r·g·b 채널별 표). 곡선이 없으면 아무 그림 (읽지 않는다).
uniform sampler2D uCurve;

out vec4 fragColor;

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// live_color.dart skinColorWeight 와 같은 식 (색상 30° 근처·적당한 채도·너무 어둡지 않음).
float skinWeight(vec3 c) {
  float mx = max(max(c.r, c.g), c.b);
  float mn = min(min(c.r, c.g), c.b);
  float d = mx - mn;
  float h = 0.0;
  if (d > 0.0) {
    if (mx == c.r) {
      h = 60.0 * mod((c.g - c.b) / d, 6.0);
    } else if (mx == c.g) {
      h = 60.0 * ((c.b - c.r) / d + 2.0);
    } else {
      h = 60.0 * ((c.r - c.g) / d + 4.0);
    }
  }
  if (h < 0.0) h += 360.0;
  float s = mx == 0.0 ? 0.0 : d / mx;
  float hueW = 1.0 - smoothstep(18.0, 28.0, abs(h - 30.0));
  float satW = smoothstep(0.015, 0.05, s) * (1.0 - smoothstep(0.7, 0.85, s));
  float valW = smoothstep(0.02, 0.06, mx);
  return hueW * satW * valW;
}

// live_color.dart warmSkinWeight 와 같은 식 (색상 5° 근처 ±22°, 42° 까지 완만하게 · 채도 · 밝기).
float warmSkinWeight(vec3 c) {
  float mx = max(max(c.r, c.g), c.b);
  float mn = min(min(c.r, c.g), c.b);
  float d = mx - mn;
  float h = 0.0;
  if (d > 0.0) {
    if (mx == c.r) {
      h = 60.0 * mod((c.g - c.b) / d, 6.0);
    } else if (mx == c.g) {
      h = 60.0 * ((c.b - c.r) / d + 2.0);
    } else {
      h = 60.0 * ((c.r - c.g) / d + 4.0);
    }
  }
  if (h < 0.0) h += 360.0;
  float s = mx == 0.0 ? 0.0 : d / mx;
  float dist = abs(mod(h - 5.0 + 180.0, 360.0) - 180.0);
  float hueW = 1.0 - smoothstep(22.0, 42.0, dist);
  float satW = smoothstep(0.04, 0.08, s) * (1.0 - smoothstep(0.55, 0.7, s));
  float valW = smoothstep(0.2, 0.3, mx);
  return hueW * satW * valW;
}

// ── 곡선·색상별 조정 (live_color.dart hslOf · live_math.dart finishOf 와 같은 식) ──

float curveAt(float v, int ch) {
  vec4 t = texture(uCurve, vec2((clamp(v, 0.0, 1.0) * 255.0 + 0.5) / 256.0, 0.5));
  return ch == 0 ? t.r : (ch == 1 ? t.g : t.b);
}

float toLinear(float c) { return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4); }

float toSrgb(float c) {
  if (c <= 0.0) return 0.0;
  if (c >= 1.0) return 1.0;
  return c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1.0 / 2.4) - 0.055;
}

float wrap360(float a) { return mod(a, 360.0); }
float wrap180(float a) { return mod(a + 180.0, 360.0) - 180.0; }

// 띠 가운데 c, 앞 띠 p, 뒤 띠 n (도). 이웃 두 띠 사이를 smoothstep 으로 나눠 합이 1.
float bandW(float h, float p, float c, float n) {
  float x = wrap180(h - c);
  if (x < 0.0) return smoothstep(0.0, 1.0, 1.0 + x / wrap360(c - p));
  return 1.0 - smoothstep(0.0, 1.0, x / wrap360(n - c));
}

vec3 lchToLinear(float l, float c, float h) {
  float hr = radians(h);
  float a = c * cos(hr);
  float b = c * sin(hr);
  float lm = l + 0.3963377774 * a + 0.2158037573 * b;
  float mm = l - 0.1055613458 * a - 0.0638541728 * b;
  float sm = l - 0.0894841775 * a - 1.2914855480 * b;
  lm = lm * lm * lm;
  mm = mm * mm * mm;
  sm = sm * sm * sm;
  return vec3(
    4.0767416621 * lm - 3.3077115913 * mm + 0.2309699292 * sm,
    -1.2684380046 * lm + 2.6097574011 * mm - 0.3413193965 * sm,
    -0.0041960863 * lm - 0.7034186147 * mm + 1.7076147010 * sm);
}

bool inGamut(vec3 v) {
  return all(greaterThanEqual(v, vec3(-1e-4))) && all(lessThanEqual(v, vec3(1.0001)));
}

vec3 hslAdjust(vec3 c) {
  vec3 lin = vec3(toLinear(c.r), toLinear(c.g), toLinear(c.b));
  float l1 = pow(max(0.4122214708 * lin.r + 0.5363325363 * lin.g + 0.0514459929 * lin.b, 0.0), 1.0 / 3.0);
  float m1 = pow(max(0.2119034982 * lin.r + 0.6806995451 * lin.g + 0.1073969566 * lin.b, 0.0), 1.0 / 3.0);
  float s1 = pow(max(0.0883024619 * lin.r + 0.2817188376 * lin.g + 0.6299787005 * lin.b, 0.0), 1.0 / 3.0);
  float L = 0.2104542553 * l1 + 0.7936177850 * m1 - 0.0040720468 * s1;
  float A = 1.9779984951 * l1 - 2.4285922050 * m1 + 0.4505937099 * s1;
  float B = 0.0259040371 * l1 + 0.7827717662 * m1 - 0.8086757660 * s1;
  float C = sqrt(A * A + B * B);
  vec3 outc = c;
  if (C >= 1e-6) {
    float h = degrees(atan(B, A));
    if (h < 0.0) h += 360.0;
    float g = smoothstep(0.02, 0.08, C);
    vec4 w0 = vec4(bandW(h, 328.0, 29.0, 60.0), bandW(h, 29.0, 60.0, 110.0),
                   bandW(h, 60.0, 110.0, 142.0), bandW(h, 110.0, 142.0, 195.0));
    vec4 w1 = vec4(bandW(h, 142.0, 195.0, 264.0), bandW(h, 195.0, 264.0, 300.0),
                   bandW(h, 264.0, 300.0, 328.0), bandW(h, 300.0, 328.0, 29.0));
    float dh = dot(w0, uHue0) + dot(w1, uHue1);
    float ds = dot(w0, uSat0) + dot(w1, uSat1);
    float dl = dot(w0, uLum0) + dot(w1, uLum1);
    float h2 = h + g * dh * 30.0;
    float l2 = clamp(L + g * dl * 0.12, 0.0, 1.0);
    float c2 = max(0.0, C * (1.0 + g * ds));
    vec3 v = lchToLinear(l2, c2, h2);
    for (int i = 0; i < 5; i++) {
      if (!inGamut(v)) {
        c2 *= 0.5;
        v = lchToLinear(l2, c2, h2);
      }
    }
    outc = vec3(toSrgb(v.r), toSrgb(v.g), toSrgb(v.b));
  }
  return outc;
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = texture(uImage, uv);
  vec3 c = src.a > 0.0 ? src.rgb / src.a : src.rgb;
  vec4 bl = texture(uBlur, uv);
  vec3 blur = bl.a > 0.0 ? bl.rgb / bl.a : bl.rgb;
  // 또렷하게: 가운데 밝기 − 이웃 4칸 평균 (피부 보정 전 원본으로 잰다 — 매끈하게 한 가운데와 안 한 이웃을 비교하면 가짜 결이 생긴다). 거리 = 긴 변 1500 마다 1칸 (sharpenRadius).
  float detail = 0.0;
  if (uSharpen > 0.0) {
    vec2 px = vec2(max(1.0, max(uSize.x, uSize.y) / 1500.0)) / uSize;
    vec4 n0 = texture(uImage, uv + vec2(px.x, 0.0));
    vec4 n1 = texture(uImage, uv - vec2(px.x, 0.0));
    vec4 n2 = texture(uImage, uv + vec2(0.0, px.y));
    vec4 n3 = texture(uImage, uv - vec2(0.0, px.y));
    vec3 a0 = n0.a > 0.0 ? n0.rgb / n0.a : n0.rgb;
    vec3 a1 = n1.a > 0.0 ? n1.rgb / n1.a : n1.rgb;
    vec3 a2 = n2.a > 0.0 ? n2.rgb / n2.a : n2.rgb;
    vec3 a3 = n3.a > 0.0 ? n3.rgb / n3.a : n3.rgb;
    detail = luma(c) - luma((a0 + a1 + a2 + a3) * 0.25);
  }
  // 피부 (live_math.dart skinOf 와 같은 식, 상수 skinEdge 0.12 · skinWarmth 0.05 · skinBrightness 0.08 · skinShine 0.18 · skinDetail 0.8).
  // 피부 판단은 흐린 그림으로 (픽셀마다 하면 얼룩이 진다).
  float w = skinWeight(blur);
  if (w > 0.0) {
    float e = (luma(c) - luma(blur)) / 0.12;
    float edge = exp(-e * e);
    float k = uSkin.x * w * edge;
    float kd = uDetail * 0.8 * w * edge;
    c = c + (blur + (c - blur) * uSkin.y - c) * k + (c - blur) * kd;
    c += vec3(uSkin.z * 0.05 + uSkin.w * 0.08, uSkin.w * 0.08, -uSkin.z * 0.05 + uSkin.w * 0.08) * w;
    float hi = smoothstep(0.72, 0.95, luma(c));
    c *= 1.0 - uShine * w * hi * 0.18;
    c = clamp(c, 0.0, 1.0);
  }
  // 안개 걷기 (live_math.dart toneOf, 상수 hazeAir 0.92 · hazeMax 0.4 · hazeSat 0.4 · hazeSkinGuard 0.8):
  // J = A + (I − A) / (1 − h). h 는 흐린 그림 밝기로 — 칸마다 어두운 채널을 찾지 않는다.
  float warm = (uDehaze != 0.0 || uSharpen > 0.0) ? warmSkinWeight(blur) : 0.0;
  if (uDehaze != 0.0) {
    float lb = luma(blur);
    float where = uDehaze > 0.0 ? smoothstep(0.1, 0.7, lb) : 0.5 + 0.5 * lb;
    float h = clamp(uDehaze * 0.4 * where * (1.0 - 0.8 * warm), -0.4, 0.4);
    vec3 j = vec3(0.92) + (c - vec3(0.92)) / (1.0 - h);
    c = clamp(mix(vec3(luma(j)), j, 1.0 + 0.4 * h), 0.0, 1.0);
  }
  float l = luma(c);
  c += uTone.x * 0.35 * l * l;
  c += uTone.y * 0.35 * (1.0 - l) * (1.0 - l);
  float mid = 1.0 - abs(l * 2.0 - 1.0);
  c += (c - blur) * uTone.w * 1.2 * mid;
  c = clamp(c, 0.0, 1.0);
  float lc = luma(c);
  float sat = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
  c = clamp(mix(vec3(lc), c, 1.0 + uTone.z * (1.0 - sat)), 0.0, 1.0);
  // 또렷하게 (상수 sharpenThreshold 0.004 · sharpenCap 0.08 · sharpenGain 1.5 · sharpenSkinGuard 0.6).
  if (uSharpen > 0.0 && abs(detail) > 0.004) {
    float m = clamp(sign(detail) * (abs(detail) - 0.004), -0.08, 0.08);
    c = clamp(c + vec3(m * uSharpen * 1.5 * (1.0 - 0.6 * warm)), 0.0, 1.0);
  }
  if (uUseCurve > 0.5) {
    c = vec3(curveAt(c.r, 0), curveAt(c.g, 1), curveAt(c.b, 2));
  }
  if (uUseHsl > 0.5) {
    c = hslAdjust(c);
  }
  fragColor = vec4(clamp(c, 0.0, 1.0) * src.a, src.a);
}
