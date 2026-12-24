#!/usr/bin/env bash
# 저장·미리보기 그리기 코드만 떼어 낸 작은 앱을 만든다 (얼굴 찾기 부품이 없어 애플칩 맥의 시뮬레이터에서도 돈다).
#   tool/device/gpu_probe/make.sh <만들 폴더>
# 코드는 복사만 한다 — 원본은 apps/mobile. 앱 이름을 같게 해 import 를 그대로 쓴다.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
app=$root/apps/mobile
out=$1
flutter create --project-name beautychange --org com.beautychange --platforms ios -e "$out" >/dev/null
cd "$out"
rm -rf test && mkdir -p lib/core/design lib/features/editor shaders assets/ai_covers integration_test test/support
cp "$app/lib/core/design/tokens.g.dart" lib/core/design/
cp -r "$app/lib/features/editor/live" lib/features/editor/
cp "$app"/shaders/live_*.frag shaders/
cp "$app/assets/ai_covers/studio_profile.webp" assets/ai_covers/
cp "$app/test/support/face_fixture.dart" test/support/
cp "$app/integration_test/gpu_probe_test.dart" integration_test/
# 저장 코드가 안 부르는 파일은 다른 부품을 찾는다 → dart_exporter 가 닿는 것만 남긴다.
python3 - <<'PY'
import os, re
seen = set()
def go(p):
    if p in seen: return
    seen.add(p)
    for m in re.findall(r"^(?:import|export|part) '([^']+)'", open(p).read(), re.M):
        if m.startswith('package:beautychange/'): go('lib/' + m.split('/', 1)[1])
go('lib/features/editor/live/dart_exporter.dart')
for f in os.listdir('lib/features/editor/live'):
    p = 'lib/features/editor/live/' + f
    if p not in seen: os.remove(p)
PY
cat >pubspec.yaml <<Y
name: beautychange
publish_to: none
environment: {sdk: ^3.14.3}
dependencies:
  beauty_engine: {path: $root/packages/beauty_engine}
  edit_core: {path: $root/packages/edit_core}
  flutter: {sdk: flutter}
  image: ^4.5.0
  material_ui: ^1.14.0
dependency_overrides:
  edit_core: {path: $root/packages/edit_core}
dev_dependencies:
  flutter_test: {sdk: flutter}
  integration_test: {sdk: flutter}
flutter:
  uses-material-design: true
  assets: [assets/ai_covers/]
  shaders: [shaders/live_tone.frag, shaders/live_warp.frag, shaders/live_camera.frag]
Y
sed -i.bak 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*/IPHONEOS_DEPLOYMENT_TARGET = 18.0/' ios/Runner.xcodeproj/project.pbxproj
flutter pub get >/dev/null
