#!/usr/bin/env bash
# 동영상 저장 셰이더 만들기 (ADR 0048): 카메라 미리보기 셰이더의 몸통 + video_look.frag.in → 안드로이드 GLES·아이폰 MSL.
# 사용: packages/beauty_engine/tool/video_shader.sh   (필요: glslangValidator, spirv-cross)
# 원본이 바뀌었는데 안 돌리면 test/video_shader_test.dart 가 막는다 (첫 줄의 원본 지문을 견준다).
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
live="$here/../../apps/mobile/shaders/live_camera.frag"
base="$here/shaders/video_look.frag.in"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
# 몸통: [video:begin]~[video:end], 건너뛸 곳([video:skip]~[video:keep]) 빼고, 그림 읽기는 source() 로.
sed -n '/\[video:begin\]/,/\[video:end\]/p' "$live" | sed '/\[video:skip\]/,/\[video:keep\]/d' |
  sed 's/texture(uImage, /source(/g' > "$tmp/body"
grep -q 'vec3 bloomAt' "$tmp/body"; ! grep -q 'uLutRight' "$tmp/body"
sed -e "/^\/\/#body/{r $tmp/body" -e 'd}' "$base" > "$tmp/look.frag"
sum="$(cat "$live" "$base" | sha256sum | cut -d' ' -f1)"
glslangValidator -G --auto-map-locations --auto-map-bindings -o "$tmp/gl.spv" "$tmp/look.frag" >/dev/null || { glslangValidator -G "$tmp/look.frag"; exit 1; }
glslangValidator -V -DBC_METAL -o "$tmp/mtl.spv" "$tmp/look.frag" >/dev/null || { glslangValidator -V -DBC_METAL "$tmp/look.frag"; exit 1; }
gl="$here/android/src/main/assets/beauty_engine/video_look.frag"
mtl="$here/ios/beauty_engine/Sources/beauty_engine/gen/VideoLookShader.g.swift"
mkdir -p "$(dirname "$gl")"
spirv-cross "$tmp/gl.spv" --es --version 100 --output "$tmp/gl.glsl"
spirv-cross "$tmp/mtl.spv" --msl --msl-version 20400 --msl-decoration-binding --rename-entry-point main videoLook frag --output "$tmp/look.metal"
{ head -1 "$tmp/gl.glsl"; echo "// 만든 파일 (tool/video_shader.sh) — 손으로 고치지 않는다. 원본 지문: $sum"; tail -n +2 "$tmp/gl.glsl"; } > "$gl"
{
  echo "// 만든 파일 (tool/video_shader.sh) — 손으로 고치지 않는다. 원본 지문: $sum"
  echo "enum VideoLookShader {"
  echo '  static let source = #"""'
  cat "$tmp/look.metal"
  echo '"""#'
  echo "}"
} > "$mtl"
echo "ok  $gl"; echo "ok  $mtl"
