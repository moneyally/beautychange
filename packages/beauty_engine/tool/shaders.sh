#!/usr/bin/env bash
# GLSL 원본 → SPIR-V → GLES 300 es·MSL 변환 검사 (설계서 12.1 셰이더 공유).
# 사용: packages/beauty_engine/tool/shaders.sh [출력 폴더]
# 필요: glslangValidator, spirv-cross. 변환 결과는 빌드 산출물이라 커밋하지 않는다.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
out="${1:-$(mktemp -d)}"
mkdir -p "$out"
for src in "$here"/shaders/*.vert "$here"/shaders/*.frag; do
  name="$(basename "$src")"
  glslangValidator -V --target-env vulkan1.1 -o "$out/$name.spv" "$src" >/dev/null
  spirv-cross "$out/$name.spv" --es --version 300 --output "$out/$name.gles.glsl"
  spirv-cross "$out/$name.spv" --msl --msl-version 20100 --output "$out/$name.metal"
  echo "ok  $name"
done
echo "출력: $out"
