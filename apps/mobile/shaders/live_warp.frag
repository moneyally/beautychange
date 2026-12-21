#version 460 core
// 실시간 렌더러 얼굴형 휘기 (ADR 0018). 얼굴 하나당 한 번 돈다.
// 식은 lib/features/editor/live/face_warp.dart TranslateWarp·ChinWarp·ScaleWarp 와 같아야 한다 (시험이 그림으로 대조).
// 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다. 키우기 = Gustafsson (1993) 4.4.2, 옮기기 = 부드러운 종 모양 (1 − ρ²/r²)²
// × 윤곽 밖 감쇠, 턱 = 아랫입술 아래 세로 띠.
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// 옮기기 12개: xy = 중심(픽셀), zw = 옮길 양(픽셀). 반경은 uR0~uR2 에 차례로 (0 이면 없음).
uniform vec4 uM0;
uniform vec4 uM1;
uniform vec4 uM2;
uniform vec4 uM3;
uniform vec4 uM4;
uniform vec4 uM5;
uniform vec4 uM6;
uniform vec4 uM7;
uniform vec4 uM8;
uniform vec4 uM9;
uniform vec4 uM10;
uniform vec4 uM11;
uniform vec4 uR0;
uniform vec4 uR1;
uniform vec4 uR2;
// 키우기·줄이기 3개: xy = 중심, z = 세기 a (+ 키움, − 줄임), w = 반경 (0 이면 없음).
uniform vec4 uS0;
uniform vec4 uS1;
uniform vec4 uS2;
// 윤곽 감쇠: uE0 = 중심 xy · 가로 축 zw, uE1 = 아래 축 xy · 타원 반지름 a b, uE2 = x 감쇠 폭 · y 켜짐(1).
uniform vec4 uE0;
uniform vec4 uE1;
uniform vec4 uE2;
// 턱: uC0 = 중심 xy · 가로 축 zw, uC1 = 아래 축 xy · 입술 아래 · 턱 끝, uC2 = 양 · x0 · x1 · tail0, uC3 = tail1 · 켜짐(1).
uniform vec4 uC0;
uniform vec4 uC1;
uniform vec4 uC2;
uniform vec4 uC3;
uniform sampler2D uImage;

out vec4 fragColor;

float maskAt(vec2 x) {
  if (uE2.y < 0.5) return 1.0;
  vec2 v = x - uE0.xy;
  float lx = dot(v, uE0.zw) / uE1.z;
  float ly = dot(v, uE1.xy) / uE1.w;
  float e = sqrt(lx * lx + ly * ly);
  return 1.0 - smoothstep(1.0, 1.0 + uE2.x, e);
}

vec2 moveSrc(vec2 x, vec4 m, float r) {
  if (r <= 0.0) return x;
  vec2 v = x - m.xy;
  float q = dot(v, v) / (r * r);
  if (q >= 1.0) return x;
  float w = (1.0 - q) * (1.0 - q) * maskAt(x);
  return x - m.zw * w;
}

vec2 chinSrc(vec2 x) {
  if (uC3.y < 0.5) return x;
  vec2 v = x - uC0.xy;
  float lx = abs(dot(v, uC0.zw));
  float ly = dot(v, uC1.xy);
  float w = smoothstep(uC1.z, uC1.w, ly) * (1.0 - smoothstep(uC2.w, uC3.x, ly)) * (1.0 - smoothstep(uC2.y, uC2.z, lx));
  return x - uC1.xy * (uC2.x * w);
}

vec2 scaleSrc(vec2 x, vec4 s) {
  float r = s.w;
  if (r <= 0.0) return x;
  vec2 v = x - s.xy;
  float rho = length(v);
  if (rho >= r || rho == 0.0) return x;
  float t = rho / r - 1.0;
  return s.xy + v * (1.0 - t * t * s.z);
}

void main() {
  vec2 x = FlutterFragCoord().xy;
  // 그리는 순서가 옮기기 → 턱 → 키우기라서 거꾸로(키우기 마지막 것부터) 적용한다.
  vec2 u = x;
  u = scaleSrc(u, uS2);
  u = scaleSrc(u, uS1);
  u = scaleSrc(u, uS0);
  u = chinSrc(u);
  u = moveSrc(u, uM11, uR2.w);
  u = moveSrc(u, uM10, uR2.z);
  u = moveSrc(u, uM9, uR2.y);
  u = moveSrc(u, uM8, uR2.x);
  u = moveSrc(u, uM7, uR1.w);
  u = moveSrc(u, uM6, uR1.z);
  u = moveSrc(u, uM5, uR1.y);
  u = moveSrc(u, uM4, uR1.x);
  u = moveSrc(u, uM3, uR0.w);
  u = moveSrc(u, uM2, uR0.z);
  u = moveSrc(u, uM1, uR0.y);
  u = moveSrc(u, uM0, uR0.x);
  // 그림 밖을 가리키면 가장자리 픽셀 (빈 칸 대신).
  vec2 uv = clamp(u, vec2(0.5), uSize - vec2(0.5)) / uSize;
  fragColor = texture(uImage, uv);
}
