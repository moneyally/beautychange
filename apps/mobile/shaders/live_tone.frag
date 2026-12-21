#version 460 core
// 실시간 렌더러 톤 단계 (ADR 0016): 하이라이트 · 그림자 · 선명도 · 생동감.
// 입력은 sRGB 값 그대로. 수식은 lib/features/editor/live/live_math.dart `toneOf` 와 같아야 한다 (시험이 그림으로 대조).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// x = 하이라이트, y = 그림자, z = 생동감, w = 선명도 (각 -1~1).
uniform vec4 uTone;
uniform sampler2D uImage;
// 선명도용 흐린 그림 (선명도 0 이면 uImage 와 같은 그림).
uniform sampler2D uBlur;

out vec4 fragColor;

float luma(vec3 c) { return dot(c, vec3(0.2126, 0.7152, 0.0722)); }

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  vec4 src = texture(uImage, uv);
  vec3 c = src.a > 0.0 ? src.rgb / src.a : src.rgb;
  float l = luma(c);
  c += uTone.x * 0.35 * l * l;
  c += uTone.y * 0.35 * (1.0 - l) * (1.0 - l);
  vec4 bl = texture(uBlur, uv);
  vec3 blur = bl.a > 0.0 ? bl.rgb / bl.a : bl.rgb;
  float mid = 1.0 - abs(l * 2.0 - 1.0);
  c += (c - blur) * uTone.w * 1.2 * mid;
  c = clamp(c, 0.0, 1.0);
  float lc = luma(c);
  float sat = max(max(c.r, c.g), c.b) - min(min(c.r, c.g), c.b);
  c = mix(vec3(lc), c, 1.0 + uTone.z * (1.0 - sat));
  fragColor = vec4(clamp(c, 0.0, 1.0) * src.a, src.a);
}
