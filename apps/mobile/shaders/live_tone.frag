#version 460 core
// 실시간 렌더러 셰이더 단계 (ADR 0016): 피부 보정(매끈·피부톤·번들거림) → 톤(하이라이트 · 그림자 · 선명도 · 생동감).
// 입력은 sRGB 값 그대로. 수식은 lib/features/editor/live/live_math.dart `toneOf` 와 같아야 한다 (시험이 그림으로 대조).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// x = 하이라이트, y = 그림자, z = 생동감, w = 선명도 (각 -1~1).
uniform vec4 uTone;
// 피부: x = 매끈, y = 결 남기기, z = 따뜻함(-1~1), w = 밝기(-1~1).
uniform vec4 uSkin;
// 번들거림 줄이기 0~1.
uniform float uShine;
uniform sampler2D uImage;
// 선명도용 흐린 그림 (선명도 0 이면 uImage 와 같은 그림).
uniform sampler2D uBlur;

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

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = texture(uImage, uv);
  vec3 c = src.a > 0.0 ? src.rgb / src.a : src.rgb;
  vec4 bl = texture(uBlur, uv);
  vec3 blur = bl.a > 0.0 ? bl.rgb / bl.a : bl.rgb;
  // 피부 (live_math.dart skinOf 와 같은 식, 상수 skinEdge 0.12 · skinWarmth 0.05 · skinBrightness 0.08 · skinShine 0.18).
  // 피부 판단은 흐린 그림으로 (픽셀마다 하면 얼룩이 진다).
  float w = skinWeight(blur);
  if (w > 0.0) {
    float e = (luma(c) - luma(blur)) / 0.12;
    float k = uSkin.x * w * exp(-e * e);
    c = c + (blur + (c - blur) * uSkin.y - c) * k;
    c += vec3(uSkin.z * 0.05 + uSkin.w * 0.08, uSkin.w * 0.08, -uSkin.z * 0.05 + uSkin.w * 0.08) * w;
    float hi = smoothstep(0.72, 0.95, luma(c));
    c *= 1.0 - uShine * w * hi * 0.18;
    c = clamp(c, 0.0, 1.0);
  }
  float l = luma(c);
  c += uTone.x * 0.35 * l * l;
  c += uTone.y * 0.35 * (1.0 - l) * (1.0 - l);
  float mid = 1.0 - abs(l * 2.0 - 1.0);
  c += (c - blur) * uTone.w * 1.2 * mid;
  c = clamp(c, 0.0, 1.0);
  float lc = luma(c);
  float sat = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
  c = mix(vec3(lc), c, 1.0 + uTone.z * (1.0 - sat));
  fragColor = vec4(clamp(c, 0.0, 1.0) * src.a, src.a);
}
