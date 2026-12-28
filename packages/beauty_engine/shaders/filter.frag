#version 450
// 필터 패스 (설계서 19.1·19.4). 순서: LUT(4면체 보간) → 강도 섞기 → 피부 보호 → 스와이프 경계.
//
// - 입력·LUT 는 sRGB 부호화 값이다 (텍스처를 sRGB 포맷으로 만들지 않는다). LUT 는 레시피를
//   sRGB 값에 적용해 구운 것이기 때문이다 (tool/lib/src/lut).
// - LUT 텍스처: 가로 size², 세로 size 의 띠. x = r + b·size, y = g. NEAREST 로 만들고 texelFetch 만 쓴다.
// - 피부 보호는 packages/edit_core/lib/src/lut/recipe.dart 의 protectSkin 과 같은 식이다. 한쪽을 고치면 다른 쪽도 고친다.

layout(location = 0) in vec2 vUv;
layout(location = 0) out vec4 outColor;

layout(set = 0, binding = 0) uniform sampler2D uImage;
layout(set = 0, binding = 1) uniform sampler2D uLutLeft;
layout(set = 0, binding = 2) uniform sampler2D uLutRight;
// 피부 마스크 (selfie_multiclass 의 얼굴·몸 피부 클래스, 0~1).
layout(set = 0, binding = 3) uniform sampler2D uSkinMask;

layout(set = 0, binding = 4, std140) uniform FilterParams {
  // 0 이면 그쪽 필터 없음(원본).
  float lutSizeLeft;
  float lutSizeRight;
  // 0~1.
  float intensityLeft;
  float intensityRight;
  float skinLeft;
  float skinRight;
  // 0~1 화면 가로 기준. 1 이면 왼쪽 필터만 그린다.
  float split;
  float pad0;
} p;

const float PI = 3.14159265358979;

vec3 lutAt(sampler2D lut, int size, int r, int g, int b) {
  return texelFetch(lut, ivec2(r + b * size, g), 0).rgb;
}

// packages/edit_core/lib/src/lut/lut3d.dart Lut3D.sample 과 같은 4면체 보간.
vec3 sampleLut(sampler2D lut, int size, vec3 c) {
  int n = size - 1;
  vec3 f = clamp(c, 0.0, 1.0) * float(n);
  ivec3 i0 = min(ivec3(floor(f)), ivec3(n - 1));
  vec3 d = f - vec3(i0);
  int r0 = i0.r;
  int g0 = i0.g;
  int b0 = i0.b;
  vec3 c000 = lutAt(lut, size, r0, g0, b0);
  vec3 c111 = lutAt(lut, size, r0 + 1, g0 + 1, b0 + 1);
  if (d.r >= d.g) {
    if (d.g >= d.b) {
      return c000 * (1.0 - d.r) + lutAt(lut, size, r0 + 1, g0, b0) * (d.r - d.g) +
             lutAt(lut, size, r0 + 1, g0 + 1, b0) * (d.g - d.b) + c111 * d.b;
    } else if (d.r >= d.b) {
      return c000 * (1.0 - d.r) + lutAt(lut, size, r0 + 1, g0, b0) * (d.r - d.b) +
             lutAt(lut, size, r0 + 1, g0, b0 + 1) * (d.b - d.g) + c111 * d.g;
    }
    return c000 * (1.0 - d.b) + lutAt(lut, size, r0, g0, b0 + 1) * (d.b - d.r) +
           lutAt(lut, size, r0 + 1, g0, b0 + 1) * (d.r - d.g) + c111 * d.g;
  }
  if (d.b >= d.g) {
    return c000 * (1.0 - d.b) + lutAt(lut, size, r0, g0, b0 + 1) * (d.b - d.g) +
           lutAt(lut, size, r0, g0 + 1, b0 + 1) * (d.g - d.r) + c111 * d.r;
  } else if (d.b >= d.r) {
    return c000 * (1.0 - d.g) + lutAt(lut, size, r0, g0 + 1, b0) * (d.g - d.b) +
           lutAt(lut, size, r0, g0 + 1, b0 + 1) * (d.b - d.r) + c111 * d.r;
  }
  return c000 * (1.0 - d.g) + lutAt(lut, size, r0, g0 + 1, b0) * (d.g - d.r) +
         lutAt(lut, size, r0 + 1, g0 + 1, b0) * (d.r - d.b) + c111 * d.b;
}

// ───── 색 공간 (packages/edit_core/lib/src/lut/color.dart 와 같은 상수) ─────

vec3 toLinear(vec3 c) {
  return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 toSrgb(vec3 c) {
  c = max(c, vec3(0.0));
  return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

// pow 는 밑이 음수면 정의되지 않으니 부호를 따로 (HANDOFF 알려진 버그 11번).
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
  // pow(x, 3.0) 은 x < 0 이면 GLSL 에서 정의되지 않는다 → 곱하기로.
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

vec3 applyFilter(sampler2D lut, float size, float intensity, float skin, vec3 src, float mask) {
  if (size < 2.0 || intensity <= 0.0) return src;
  vec3 graded = clamp(sampleLut(lut, int(size), src), 0.0, 1.0);
  vec3 mixed = mix(src, graded, intensity);
  return skin > 0.0 ? protectSkin(src, mixed, skin * mask) : mixed;
}

void main() {
  vec4 src = texture(uImage, vUv);
  float mask = texture(uSkinMask, vUv).r;
  bool right = p.split < 1.0 && vUv.x >= p.split;
  vec3 c = right
      ? applyFilter(uLutRight, p.lutSizeRight, p.intensityRight, p.skinRight, src.rgb, mask)
      : applyFilter(uLutLeft, p.lutSizeLeft, p.intensityLeft, p.skinLeft, src.rgb, mask);
  outColor = vec4(c, src.a);
}
