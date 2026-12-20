#version 450
// 화면 전체 삼각형 하나. 정점 버퍼 없이 gl_VertexIndex 로 만든다.
layout(location = 0) out vec2 vUv;

void main() {
  vec2 pos = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
  vUv = pos;
  gl_Position = vec4(pos * 2.0 - 1.0, 0.0, 1.0);
}
