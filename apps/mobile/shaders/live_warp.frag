#version 460 core
// 실시간 렌더러 얼굴형 휘기 (ADR 0018·0039). 얼굴 하나당 한 번 돈다.
// 식은 lib/features/editor/live/face_warp.dart PatchWarp·TranslateWarp·BandWarp·ScaleWarp 와 같아야 한다 (시험이 그림으로 대조).
// 결과 픽셀이 가져올 원본 위치를 거꾸로 구한다. 키우기 = Gustafsson (1993) 4.4.2, 옮기기 = 부드러운 종 모양 (1 − ρ²/r²)²
// × 윤곽 밖 감쇠, 세로 띠 = 턱·중안부·인중·이마, 부위 = 코·입·눈·눈썹 (타원 안에서 옮기기 + 늘이기 + 돌리기).
#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
// 값은 vec4 묶음(배열)으로 넘긴다: 애플 그래픽(Metal)은 따로 선언한 uniform 하나가 칸 하나를 쓰고 칸은 31개뿐이다.
// 넘치면 오류 없이 그림이 통째로 비어 나온다 (2026-12-25, 85칸 → 아이폰에서 얼굴형이 안 그려짐, shader_limits_test.dart).
// 옮기기 16개: xy = 중심(픽셀), zw = 옮길 양(픽셀). 반경은 uR 에 네 개씩 차례로 (0 이면 없음).
uniform vec4 uM[16];
uniform vec4 uR[4];
// 키우기·줄이기 3개: xy = 중심, z = 세기 a (+ 키움, − 줄임), w = 반경 (0 이면 없음).
uniform vec4 uS[3];
// 윤곽 감쇠: 0 = 중심 xy · 가로 축 zw, 1 = 아래 축 xy · 타원 반지름 a b, 2 = x 감쇠 폭 · y 켜짐(1).
uniform vec4 uE[3];
// 세로 띠 4개 × 4칸: 중심 xy · 가로 축 zw / 아래 축 xy · 시작 · 끝 / 양 · x0 · x1 · tail0 / tail1 · 켜짐(1).
uniform vec4 uB[16];
// 부위 14개 × 3칸: 중심 xy · 타원 반지름 rx ry (0 이면 없음) / 옮기기 xy(얼굴 축) · 늘이기 sx sy / 돌리기 · 가로 축 xy · 아래 축 방향(±1).
uniform vec4 uP[42];
uniform sampler2D uImage;

out vec4 fragColor;

float maskAt(vec2 x) {
  if (uE[2].y < 0.5) return 1.0;
  vec2 v = x - uE[0].xy;
  float lx = dot(v, uE[0].zw) / uE[1].z;
  float ly = dot(v, uE[1].xy) / uE[1].w;
  float e = sqrt(lx * lx + ly * ly);
  return 1.0 - smoothstep(1.0, 1.0 + uE[2].x, e);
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
  u = scaleSrc(u, uS[2]);
  u = scaleSrc(u, uS[1]);
  u = scaleSrc(u, uS[0]);
  u = bandSrc(u, uB[12], uB[13], uB[14], uB[15]);
  u = bandSrc(u, uB[8], uB[9], uB[10], uB[11]);
  u = bandSrc(u, uB[4], uB[5], uB[6], uB[7]);
  u = bandSrc(u, uB[0], uB[1], uB[2], uB[3]);
  u = moveSrc(u, uM[15], uR[3].w);
  u = moveSrc(u, uM[14], uR[3].z);
  u = moveSrc(u, uM[13], uR[3].y);
  u = moveSrc(u, uM[12], uR[3].x);
  u = moveSrc(u, uM[11], uR[2].w);
  u = moveSrc(u, uM[10], uR[2].z);
  u = moveSrc(u, uM[9], uR[2].y);
  u = moveSrc(u, uM[8], uR[2].x);
  u = moveSrc(u, uM[7], uR[1].w);
  u = moveSrc(u, uM[6], uR[1].z);
  u = moveSrc(u, uM[5], uR[1].y);
  u = moveSrc(u, uM[4], uR[1].x);
  u = moveSrc(u, uM[3], uR[0].w);
  u = moveSrc(u, uM[2], uR[0].z);
  u = moveSrc(u, uM[1], uR[0].y);
  u = moveSrc(u, uM[0], uR[0].x);
  u = patchSrc(u, uP[39], uP[40], uP[41]);
  u = patchSrc(u, uP[36], uP[37], uP[38]);
  u = patchSrc(u, uP[33], uP[34], uP[35]);
  u = patchSrc(u, uP[30], uP[31], uP[32]);
  u = patchSrc(u, uP[27], uP[28], uP[29]);
  u = patchSrc(u, uP[24], uP[25], uP[26]);
  u = patchSrc(u, uP[21], uP[22], uP[23]);
  u = patchSrc(u, uP[18], uP[19], uP[20]);
  u = patchSrc(u, uP[15], uP[16], uP[17]);
  u = patchSrc(u, uP[12], uP[13], uP[14]);
  u = patchSrc(u, uP[9], uP[10], uP[11]);
  u = patchSrc(u, uP[6], uP[7], uP[8]);
  u = patchSrc(u, uP[3], uP[4], uP[5]);
  u = patchSrc(u, uP[0], uP[1], uP[2]);
  // 그림 밖을 가리키면 가장자리 픽셀 (빈 칸 대신).
  vec2 uv = clamp(u, vec2(0.5), uSize - vec2(0.5)) / uSize;
  fragColor = texture(uImage, uv);
}
