#version 460 core
// 실시간 렌더러 얼굴형 휘기 (ADR 0018·0039). 얼굴 하나당 한 번 돈다.
// 식은 lib/features/editor/live/face_warp.dart PatchWarp·TranslateWarp·BandWarp·ScaleWarp 와 같아야 한다 (시험이 그림으로 대조).
// 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다. 키우기 = Gustafsson (1993) 4.4.2, 옮기기 = 부드러운 종 모양 (1 − ρ²/r²)²
// × 윤곽 밖 감쇠, 세로 띠 = 턱·중안부·인중·이마, 부위 = 코·입·눈·눈썹 (타원 안에서 옮기기 + 늘이기 + 돌리기).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// 옮기기 16개: xy = 중심(픽셀), zw = 옮길 양(픽셀). 반경은 uR0~uR3 에 차례로 (0 이면 없음).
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
uniform vec4 uM12;
uniform vec4 uM13;
uniform vec4 uM14;
uniform vec4 uM15;
uniform vec4 uR0;
uniform vec4 uR1;
uniform vec4 uR2;
uniform vec4 uR3;
// 키우기·줄이기 3개: xy = 중심, z = 세기 a (+ 키움, − 줄임), w = 반경 (0 이면 없음).
uniform vec4 uS0;
uniform vec4 uS1;
uniform vec4 uS2;
// 윤곽 감쇠: uE0 = 중심 xy · 가로 축 zw, uE1 = 아래 축 xy · 타원 반지름 a b, uE2 = x 감쇠 폭 · y 켜짐(1).
uniform vec4 uE0;
uniform vec4 uE1;
uniform vec4 uE2;
// 세로 띠 4개: a = 중심 xy · 가로 축 zw, b = 아래 축 xy · 시작 · 끝, c = 양 · x0 · x1 · tail0, d = tail1 · 켜짐(1).
uniform vec4 uB0a;
uniform vec4 uB0b;
uniform vec4 uB0c;
uniform vec4 uB0d;
uniform vec4 uB1a;
uniform vec4 uB1b;
uniform vec4 uB1c;
uniform vec4 uB1d;
uniform vec4 uB2a;
uniform vec4 uB2b;
uniform vec4 uB2c;
uniform vec4 uB2d;
uniform vec4 uB3a;
uniform vec4 uB3b;
uniform vec4 uB3c;
uniform vec4 uB3d;
// 부위 14개: a = 중심 xy · 타원 반지름 rx ry (0 이면 없음), b = 옮기기 xy(얼굴 축) · 늘이기 sx sy, c = 돌리기 · 가로 축 xy · 아래 축 방향(±1).
uniform vec4 uP0a;
uniform vec4 uP0b;
uniform vec4 uP0c;
uniform vec4 uP1a;
uniform vec4 uP1b;
uniform vec4 uP1c;
uniform vec4 uP2a;
uniform vec4 uP2b;
uniform vec4 uP2c;
uniform vec4 uP3a;
uniform vec4 uP3b;
uniform vec4 uP3c;
uniform vec4 uP4a;
uniform vec4 uP4b;
uniform vec4 uP4c;
uniform vec4 uP5a;
uniform vec4 uP5b;
uniform vec4 uP5c;
uniform vec4 uP6a;
uniform vec4 uP6b;
uniform vec4 uP6c;
uniform vec4 uP7a;
uniform vec4 uP7b;
uniform vec4 uP7c;
uniform vec4 uP8a;
uniform vec4 uP8b;
uniform vec4 uP8c;
uniform vec4 uP9a;
uniform vec4 uP9b;
uniform vec4 uP9c;
uniform vec4 uP10a;
uniform vec4 uP10b;
uniform vec4 uP10c;
uniform vec4 uP11a;
uniform vec4 uP11b;
uniform vec4 uP11c;
uniform vec4 uP12a;
uniform vec4 uP12b;
uniform vec4 uP12c;
uniform vec4 uP13a;
uniform vec4 uP13b;
uniform vec4 uP13c;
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

vec2 bandSrc(vec2 x, vec4 a, vec4 b, vec4 c, vec4 d) {
  if (d.y < 0.5) return x;
  vec2 v = x - a.xy;
  float lx = abs(dot(v, a.zw));
  float ly = dot(v, b.xy);
  float w = smoothstep(b.z, b.w, ly) * (1.0 - smoothstep(c.w, d.x, ly)) * (1.0 - smoothstep(c.y, c.z, lx));
  return x - b.xy * (c.x * w);
}

vec2 patchSrc(vec2 x, vec4 a, vec4 b, vec4 c) {
  if (a.z <= 0.0) return x;
  vec2 v = x - a.xy;
  vec2 ax = c.yz;
  vec2 dn = vec2(-ax.y, ax.x) * c.w;
  float lx = dot(v, ax);
  float ly = dot(v, dn);
  float qx = lx / a.z;
  float qy = ly / a.w;
  float q = qx * qx + qy * qy;
  if (q >= 1.0) return x;
  float w = (1.0 - q) * (1.0 - q);
  return x - ax * (w * (b.x + b.z * lx - c.x * ly)) - dn * (w * (b.y + c.x * lx + b.w * ly));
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
  // 그리는 순서가 부위 → 옮기기 → 세로 띠 → 키우기라서 거꾸로(키우기 마지막 것부터) 적용한다.
  vec2 u = x;
  u = scaleSrc(u, uS2);
  u = scaleSrc(u, uS1);
  u = scaleSrc(u, uS0);
  u = bandSrc(u, uB3a, uB3b, uB3c, uB3d);
  u = bandSrc(u, uB2a, uB2b, uB2c, uB2d);
  u = bandSrc(u, uB1a, uB1b, uB1c, uB1d);
  u = bandSrc(u, uB0a, uB0b, uB0c, uB0d);
  u = moveSrc(u, uM15, uR3.w);
  u = moveSrc(u, uM14, uR3.z);
  u = moveSrc(u, uM13, uR3.y);
  u = moveSrc(u, uM12, uR3.x);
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
  u = patchSrc(u, uP13a, uP13b, uP13c);
  u = patchSrc(u, uP12a, uP12b, uP12c);
  u = patchSrc(u, uP11a, uP11b, uP11c);
  u = patchSrc(u, uP10a, uP10b, uP10c);
  u = patchSrc(u, uP9a, uP9b, uP9c);
  u = patchSrc(u, uP8a, uP8b, uP8c);
  u = patchSrc(u, uP7a, uP7b, uP7c);
  u = patchSrc(u, uP6a, uP6b, uP6c);
  u = patchSrc(u, uP5a, uP5b, uP5c);
  u = patchSrc(u, uP4a, uP4b, uP4c);
  u = patchSrc(u, uP3a, uP3b, uP3c);
  u = patchSrc(u, uP2a, uP2b, uP2c);
  u = patchSrc(u, uP1a, uP1b, uP1c);
  u = patchSrc(u, uP0a, uP0b, uP0c);
  // 그림 밖을 가리키면 가장자리 픽셀 (빈 칸 대신).
  vec2 uv = clamp(u, vec2(0.5), uSize - vec2(0.5)) / uSize;
  fragColor = texture(uImage, uv);
}
