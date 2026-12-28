#version 460 core
// 실시간 카메라 필터 (ADR 0023): 카메라 미리보기 위에 ImageFilter.shader 로 건다 (Impeller 에서만).
// 순서는 packages/beauty_engine/shaders/filter.frag 와 같다: LUT(4면체 보간) → 강도 섞기 → 피부 변화 상한 → 스와이프 경계.
// 수식은 filter.frag · packages/edit_core/lib/src/lut/recipe.dart · lib/features/editor/live/live_color.dart 와 같아야 한다.
//
// Flutter 실행 셰이더 제약 (docs.flutter.dev fragment-shaders): 두 인자 texture() 만 → texelFetch 대신 칸 한가운데를
// 가까운 점(FilterQuality.none)으로 읽는다. 첫 float 칸(vec2)과 첫 sampler 는 엔진이 넣는다 (입력 그림·크기).
// GLES 는 엔진이 넣은 입력 그림의 y 가 뒤집혀 있어 바로잡는다.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// x = LUT 한 변 칸 수 (0 = 필터 없음), y = 강도 0~1, z = 피부 보호 0~1.
uniform vec4 uLeft;
uniform vec4 uRight;
// 화면 가로 0~1 경계. 1 이면 왼쪽 필터만.
uniform float uSplit;
// 피부 보정 (live_math.dart skinOf 와 같은 식): x = 매끈 0~1, y = 결 0~1, z = 따뜻함 -1~1, w = 밝기 -1~1.
uniform vec4 uSkin;
// 번들거림 누르기 0~1.
uniform float uShine;
// 살짝 흐리게: x = 섞는 정도 0~1, y = 흐림 폭(긴 변 비율). 뽀샤시: x = 세기 0~1, y = 퍼짐 0.5~1.5. (live_effects.dart 와 같은 식)
uniform vec2 uSoft;
uniform vec2 uBloom;
// 빛번짐(필름 할레이션) 0~1: 아주 밝은 빛 둘레가 붉게 번진다. (live_effects.dart 와 같은 식)
uniform float uHalation;
// 눈 크기 (ADR 0064): 눈마다 가운데 0~1, 반지름(가로 비율), 세기. 세기 0 = 없음. 얼굴 셋까지.
uniform vec4 uEye0;
uniform vec4 uEye1;
uniform vec4 uEye2;
uniform vec4 uEye3;
uniform vec4 uEye4;
uniform vec4 uEye5;
// 1 = 손으로 필터를 넘기는 중 (미리보기만). 둘레를 보는 점을 반만 써서 손을 따라가게 하고, 멈추면 0 = 저장본과 같은 그림.
uniform float uMoving;
uniform sampler2D uImage;
uniform sampler2D uLutLeft;
uniform sampler2D uLutRight;

out vec4 fragColor;

// [video:begin] 여기부터 [video:end] 까지는 동영상 저장 셰이더도 그대로 쓴다 (packages/beauty_engine/tool/video_shader.sh, ADR 0048).
// 고치면 그 스크립트를 다시 돌린다 — 안 돌리면 beauty_engine 시험이 막는다.

// LUT 띠: 가로 size², 세로 size. x = r + b·size, y = g.
// 스키아(SkSL) 번역은 sampler 를 함수 인자로 못 받아서, 같은 몸통을 매크로로 두 번 만든다 (왼쪽·오른쪽 LUT).
#define LUT_AT(S, size, r, g, b) \
  texture(S, vec2(((r) + (b) * (size) + 0.5) / ((size) * (size)), ((g) + 0.5) / (size))).rgb

// packages/edit_core/lib/src/lut/lut3d.dart Lut3D.sample 과 같은 4면체 보간.
#define DEFINE_SAMPLE_LUT(NAME, S)                                                           \
  vec3 NAME(float size, vec3 c) {                                                            \
    float n = size - 1.0;                                                                    \
    vec3 f = clamp(c, 0.0, 1.0) * n;                                                         \
    vec3 i0 = min(floor(f), vec3(n - 1.0));                                                  \
    vec3 d = f - i0;                                                                         \
    float r0 = i0.r;                                                                         \
    float g0 = i0.g;                                                                         \
    float b0 = i0.b;                                                                         \
    vec3 c000 = LUT_AT(S, size, r0, g0, b0);                                                 \
    vec3 c111 = LUT_AT(S, size, r0 + 1.0, g0 + 1.0, b0 + 1.0);                               \
    if (d.r >= d.g) {                                                                        \
      if (d.g >= d.b) {                                                                      \
        return c000 * (1.0 - d.r) + LUT_AT(S, size, r0 + 1.0, g0, b0) * (d.r - d.g) +        \
               LUT_AT(S, size, r0 + 1.0, g0 + 1.0, b0) * (d.g - d.b) + c111 * d.b;            \
      } else if (d.r >= d.b) {                                                               \
        return c000 * (1.0 - d.r) + LUT_AT(S, size, r0 + 1.0, g0, b0) * (d.r - d.b) +        \
               LUT_AT(S, size, r0 + 1.0, g0, b0 + 1.0) * (d.b - d.g) + c111 * d.g;            \
      }                                                                                      \
      return c000 * (1.0 - d.b) + LUT_AT(S, size, r0, g0, b0 + 1.0) * (d.b - d.r) +          \
             LUT_AT(S, size, r0 + 1.0, g0, b0 + 1.0) * (d.r - d.g) + c111 * d.g;              \
    }                                                                                        \
    if (d.b >= d.g) {                                                                        \
      return c000 * (1.0 - d.b) + LUT_AT(S, size, r0, g0, b0 + 1.0) * (d.b - d.g) +          \
             LUT_AT(S, size, r0, g0 + 1.0, b0 + 1.0) * (d.g - d.r) + c111 * d.r;              \
    } else if (d.b >= d.r) {                                                                 \
      return c000 * (1.0 - d.g) + LUT_AT(S, size, r0, g0 + 1.0, b0) * (d.g - d.b) +          \
             LUT_AT(S, size, r0, g0 + 1.0, b0 + 1.0) * (d.b - d.r) + c111 * d.r;              \
    }                                                                                        \
    return c000 * (1.0 - d.g) + LUT_AT(S, size, r0, g0 + 1.0, b0) * (d.g - d.r) +            \
           LUT_AT(S, size, r0 + 1.0, g0 + 1.0, b0) * (d.r - d.b) + c111 * d.b;                \
  }

DEFINE_SAMPLE_LUT(sampleLeft, uLutLeft)
// [video:skip]
DEFINE_SAMPLE_LUT(sampleRight, uLutRight)
// [video:keep]

// ───── 색 공간 (packages/edit_core/lib/src/lut/color.dart 와 같은 상수) ─────

vec3 toLinear(vec3 c) {
  return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 toSrgb(vec3 c) {
  c = max(c, vec3(0.0));
  return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

float cbrtSigned(float x) { return sign(x) * pow(abs(x), 1.0 / 3.0); }
float cube(float x) { return x * x * x; }

vec3 srgbToOkLch(vec3 c) {
  vec3 lin = toLinear(c);
  float l = cbrtSigned(dot(vec3(0.4122214708, 0.5363325363, 0.0514459929), lin));
  float m = cbrtSigned(dot(vec3(0.2119034982, 0.6806995451, 0.1073969566), lin));
  float s = cbrtSigned(dot(vec3(0.0883024619, 0.2817188376, 0.6299787005), lin));
  float okL = 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s;
  float okA = 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s;
  float okB = 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s;
  float h = degrees(atan(okB, okA));
  return vec3(okL, length(vec2(okA, okB)), h < 0.0 ? h + 360.0 : h);
}

vec3 okLchToSrgb(vec3 v) {
  float hr = radians(v.z);
  float a = v.y * cos(hr);
  float b = v.y * sin(hr);
  float l = cube(v.x + 0.3963377774 * a + 0.2158037573 * b);
  float m = cube(v.x - 0.1055613458 * a - 0.0638541728 * b);
  float s = cube(v.x - 0.0894841775 * a - 1.2914855480 * b);
  return toSrgb(vec3(
      4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s,
      -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s,
      -0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s));
}

vec3 rgbToHsv(vec3 c) {
  float mx = max(c.r, max(c.g, c.b));
  float mn = min(c.r, min(c.g, c.b));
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
  return vec3(h, mx <= 0.0 ? 0.0 : d / mx, mx);
}

float hueDelta(float from, float to) {
  return mod(to - from + 540.0, 360.0) - 180.0;
}

// recipe.dart protectSkin (ADR 0021): 피부 색상·채도 변화에 부드러운 상한, 밝기는 필터 결과 그대로.
// 카메라에는 피부 마스크가 없어 색으로만 판단한다 (live_color.dart 와 같음).
const float SKIN_HUE_CAP = 4.0;
const float SKIN_CHROMA_CAP = 0.1;

float softCap(float x, float m) { return x / sqrt(1.0 + (x / m) * (x / m)); }

vec3 protectSkin(vec3 inputColor, vec3 outputColor, float amount) {
  vec3 hsv = rgbToHsv(inputColor);
  // 연한 색(벽·흰 옷)일수록 색상 경계를 넓고 완만하게: 카메라 색 잡음이 경계를 넘나들며 얼룩이 커지지 않게 (ADR 0021 보탬).
  float pale = 1.0 - smoothstep(0.05, 0.18, hsv.y);
  float far = 180.0 - abs(abs(hsv.x - 30.0) - 180.0);
  float hueW = 1.0 - smoothstep(18.0 - 8.0 * pale, 28.0 + 42.0 * pale, far);
  float satW = smoothstep(0.015, 0.05, hsv.y) * (1.0 - smoothstep(0.7, 0.85, hsv.y));
  float valW = smoothstep(0.02, 0.06, hsv.z);
  float w = hueW * satW * valW * amount;
  if (w <= 0.0) return outputColor;
  vec3 a = srgbToOkLch(inputColor);
  vec3 b = srgbToOkLch(outputColor);
  float dh = hueDelta(a.z, b.z);
  float dc = b.y - a.y;
  float h2 = dh + (softCap(dh, SKIN_HUE_CAP) - dh) * w;
  float cm = SKIN_CHROMA_CAP * max(a.y, 0.02);
  float c2 = dc + (softCap(dc, cm) - dc) * w;
  return clamp(okLchToSrgb(vec3(b.x, max(0.0, a.y + c2), a.z + h2)), 0.0, 1.0);
}

// 강도 섞기 → 피부 변화 상한 (filter.frag applyFilter 와 같음). [graded] 는 LUT 를 거친 색.
vec3 finish(vec4 p, vec3 src, vec3 graded) {
  vec3 mixed = mix(src, clamp(graded, 0.0, 1.0), p.y);
  return p.z > 0.0 ? protectSkin(src, mixed, p.z) : mixed;
}

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

// 피부 판단 (live_tone.frag skinWeight · live_color.dart skinColorWeight 와 같은 식).
float skinWeight(vec3 c) {
  vec3 hsv = rgbToHsv(c);
  float hueW = 1.0 - smoothstep(18.0, 28.0, abs(hsv.x - 30.0));
  float satW = smoothstep(0.015, 0.05, hsv.y) * (1.0 - smoothstep(0.7, 0.85, hsv.y));
  float valW = smoothstep(0.02, 0.06, hsv.z);
  return hueW * satW * valW;
}

vec3 unpremul(vec4 p) { return p.a > 0.0 ? p.rgb / p.a : p.rgb; }

// 흐린 그림 대신 둘레 12점 + 가운데 가우시안 (편집기는 sigma = 긴 변/200 흐림 그림을 따로 만든다).
// 카메라 미리보기는 입력 그림이 하나뿐이라 셰이더 안에서 근사한다 — 반경 1σ 6점, 2σ 6점(30° 엇갈림).
vec3 blurAt(vec2 uv, float share) {
  float sigma = max(uSize.x, uSize.y) * share;
  vec2 px = vec2(1.0) / uSize;
  vec3 sum = unpremul(texture(uImage, uv));
  float wsum = 1.0;
  for (int i = 0; i < 6; i++) {
    float a = float(i) * 1.0471976;
    vec2 d1 = vec2(cos(a), sin(a)) * sigma;
    vec2 d2 = vec2(cos(a + 0.5235988), sin(a + 0.5235988)) * 2.0 * sigma;
    sum += unpremul(texture(uImage, uv + d1 * px)) * 0.6065;
    sum += unpremul(texture(uImage, uv + d2 * px)) * 0.1353;
    wsum += 0.6065 + 0.1353;
  }
  return sum / wsum;
}

// live_math.dart skinOf: 피부만 흐린 쪽으로 섞되 밝기 경계는 덜, 결은 다시 넣고, 톤·번들거림.
vec3 applySkin(vec3 c, vec3 blur) {
  float w = skinWeight(blur);
  if (w <= 0.0) return c;
  float e = (luma(c) - luma(blur)) / 0.12;
  float k = uSkin.x * w * exp(-e * e);
  c = c + (blur + (c - blur) * uSkin.y - c) * k;
  c += vec3(uSkin.z * 0.05 + uSkin.w * 0.08, uSkin.w * 0.08, -uSkin.z * 0.05 + uSkin.w * 0.08) * w;
  float hi = smoothstep(0.72, 0.95, luma(c));
  c *= 1.0 - uShine * w * hi * 0.18;
  return clamp(c, 0.0, 1.0);
}

// 뽀샤시 (live_effects.dart bloom): 밝은 곳(0.6↑)만 뽑아 작은(긴 변/90)·큰(긴 변/28) 흐림 두 겹을 화면 섞기.
// 흐림 그림을 따로 만들면 카메라 그림을 네 번 더 그려야 해서(발열), 두 겹을 24점으로 함께 어림한다.
// 점 자리는 픽셀마다 조금씩 돌려 밝은 불빛이 점박이로 겹쳐 보이지 않게 한다.
vec3 bloomAt(vec2 uv, vec2 frag) {
  float side = max(uSize.x, uSize.y) * uBloom.y;
  vec2 px = vec2(1.0) / uSize;
  float turn = fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715)))) * 6.2831853;
  float near = 0.0;
  float wide = 0.0;
  for (int i = 0; i < 12; i++) {
    float t = (float(i) + 0.5) / 12.0;
    // 가우시안에서 같은 무게로 뽑은 반지름 → 점마다 무게가 같다.
    float r = sqrt(-2.0 * log(1.0 - t * 0.96));
    float a = turn + float(i) * 2.3999632;
    vec2 d = vec2(cos(a), sin(a)) * r * side;
    near += clamp(2.5 * luma(unpremul(texture(uImage, clamp(uv + d / 90.0 * px, 0.0, 1.0)))) - 1.5, 0.0, 1.0);
    wide += clamp(2.5 * luma(unpremul(texture(uImage, clamp(uv - d / 28.0 * px, 0.0, 1.0)))) - 1.5, 0.0, 1.0);
  }
  vec3 tint = vec3(1.0, 0.98, 0.94);
  vec3 keep = 1.0 - tint * (near / 12.0) * 0.55 * uBloom.x;
  return keep * (1.0 - tint * (wide / 12.0) * 0.4 * uBloom.x);
}
// 빛번짐 (live_effects.dart halation): 아주 밝은 곳(0.75↑)만 붉게 물들여 진하고 좁은 겹(긴 변/150)과 옅고 넓은 겹(긴 변/42)을
// 화면 섞기. 뽀샤시와 같은 점 뿌리기로 어림한다.
vec3 halationAt(vec2 uv, vec2 frag) {
  float side = max(uSize.x, uSize.y);
  vec2 px = vec2(1.0) / uSize;
  float turn = fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715)))) * 6.2831853;
  vec3 tint = vec3(1.0, 0.35, 0.08);
  vec3 near = vec3(0.0);
  vec3 wide = vec3(0.0);
  for (int i = 0; i < 12; i++) {
    float t = (float(i) + 0.5) / 12.0;
    float r = sqrt(-2.0 * log(1.0 - t * 0.96));
    float a = turn + float(i) * 2.3999632;
    vec2 d = vec2(cos(a), sin(a)) * r * side;
    // 색마다 문턱은 같고(−3) 세기만 다르다 → 붉은빛이 먼저, 가장 밝은 데서만 노랗게.
    near += clamp(4.0 * luma(unpremul(texture(uImage, clamp(uv + d / 150.0 * px, 0.0, 1.0)))) - 3.0, 0.0, 1.0) * tint;
    wide += clamp(4.0 * luma(unpremul(texture(uImage, clamp(uv - d / 42.0 * px, 0.0, 1.0)))) - 3.0, 0.0, 1.0) * tint;
  }
  return (1.0 - near / 12.0 * min(uHalation * 0.9, 1.0)) * (1.0 - wide / 12.0 * min(uHalation * 0.55, 1.0));
}

// 눈 둘레를 키울 때 이 자리에 보일 원래 자리 (face_warp.dart ScaleWarp 와 같은 식).
vec2 eyeSource(vec2 p, vec4 e) {
  vec2 v = p - e.xy;
  float rho = length(v * vec2(1.0, uSize.y / uSize.x));
  if (e.w == 0.0 || rho >= e.z) return p;
  float t = rho / e.z - 1.0;
  return e.xy + v * (1.0 - t * t * e.w);
}
vec2 eyesSource(vec2 p) {
  p = eyeSource(p, uEye0);
  p = eyeSource(p, uEye1);
  p = eyeSource(p, uEye2);
  p = eyeSource(p, uEye3);
  p = eyeSource(p, uEye4);
  return eyeSource(p, uEye5);
}
// [video:end]

// 넘기는 동안의 흐림: blurAt 의 고리 점을 하나 걸러 (무게는 그대로).
vec3 blurMoving(vec2 uv, float share) {
  float sigma = max(uSize.x, uSize.y) * share;
  vec2 px = vec2(1.0) / uSize;
  vec3 sum = unpremul(texture(uImage, uv));
  float wsum = 1.0;
  for (int i = 0; i < 3; i++) {
    float a = float(i) * 2.0943951;
    vec2 d1 = vec2(cos(a), sin(a)) * sigma;
    vec2 d2 = vec2(cos(a + 1.5707963), sin(a + 1.5707963)) * 2.0 * sigma;
    sum += unpremul(texture(uImage, uv + d1 * px)) * 1.213;
    sum += unpremul(texture(uImage, uv + d2 * px)) * 0.2706;
    wsum += 1.4836;
  }
  return sum / wsum;
}

// 넘기는 동안의 번짐: 점 12개로 좁은 겹·넓은 겹을 여섯씩 (뽀샤시·빛번짐 같은 점 뿌리기).
vec3 glowMoving(vec2 uv, vec2 frag, float spread, vec2 reach, float gain, vec3 tint, vec2 mixing) {
  float side = max(uSize.x, uSize.y) * spread;
  vec2 px = vec2(1.0) / uSize;
  float turn = fract(52.9829189 * fract(dot(frag, vec2(0.06711056, 0.00583715)))) * 6.2831853;
  float near = 0.0;
  float wide = 0.0;
  for (int i = 0; i < 6; i++) {
    float t = (float(i) + 0.5) / 6.0;
    float r = sqrt(-2.0 * log(1.0 - t * 0.96));
    float a = turn + float(i) * 2.3999632;
    vec2 d = vec2(cos(a), sin(a)) * r * side;
    near += clamp(gain * luma(unpremul(texture(uImage, clamp(uv + d / reach.x * px, 0.0, 1.0)))) - (gain - 1.0), 0.0, 1.0);
    wide += clamp(gain * luma(unpremul(texture(uImage, clamp(uv - d / reach.y * px, 0.0, 1.0)))) - (gain - 1.0), 0.0, 1.0);
  }
  return (1.0 - tint * (near / 6.0) * mixing.x) * (1.0 - tint * (wide / 6.0) * mixing.y);
}

void main() {
  // 안드로이드(OpenGLES)도 그림이 위에서 아래로 놓인다 (Flutter 3.47 부터). 예전처럼 여기서 뒤집으면 거꾸로 보인다
  // (docs.flutter.dev/release/breaking-changes/opengles-render-to-texture-top-down).
  vec2 pos = FlutterFragCoord().xy / uSize;
  vec2 uv = eyesSource(pos);
  vec4 px = texture(uImage, uv);
  vec3 src = px.a > 0.0 ? px.rgb / px.a : px.rgb;
  vec3 c = src;
  if (uSplit < 1.0 && pos.x >= uSplit) {
    if (uRight.x >= 2.0 && uRight.y > 0.0) c = finish(uRight, src, sampleRight(uRight.x, src));
  } else if (uLeft.x >= 2.0 && uLeft.y > 0.0) {
    c = finish(uLeft, src, sampleLeft(uLeft.x, src));
  }
  // 편집기 순서(필터 → 피부)와 같게. 흐린 그림은 원본 둘레로 구하고 가운데에서 필터가 바꾼 만큼 옮긴다(1차 근사).
  if (uSkin.x > 0.0 || uSkin.z != 0.0 || uSkin.w != 0.0 || uShine > 0.0) {
    vec3 around = uMoving > 0.5 ? blurMoving(uv, 1.0 / 200.0) : blurAt(uv, 1.0 / 200.0);
    vec3 blur = clamp(around + (c - src), 0.0, 1.0);
    c = applySkin(c, blur);
  }
  // 저장과 같은 순서: 색·피부가 끝난 다음 살짝 흐리게 → 뽀샤시.
  vec2 frag = FlutterFragCoord().xy;
  if (uSoft.x > 0.0) {
    vec3 around = uMoving > 0.5 ? blurMoving(uv, uSoft.y) : blurAt(uv, uSoft.y);
    c = mix(c, clamp(around + (c - src), 0.0, 1.0), uSoft.x);
  }
  if (uHalation > 0.0) {
    c = 1.0 - (1.0 - c) * (uMoving > 0.5
        ? glowMoving(uv, frag, 1.0, vec2(150.0, 42.0), 4.0, vec3(1.0, 0.35, 0.08),
                     vec2(min(uHalation * 0.9, 1.0), min(uHalation * 0.55, 1.0)))
        : halationAt(uv, frag));
  }
  if (uBloom.x > 0.0) {
    c = 1.0 - (1.0 - c) * (uMoving > 0.5
        ? glowMoving(uv, frag, uBloom.y, vec2(90.0, 28.0), 2.5, vec3(1.0, 0.98, 0.94),
                     vec2(0.55, 0.4) * uBloom.x)
        : bloomAt(uv, frag));
  }
  fragColor = vec4(c * px.a, px.a);
}
