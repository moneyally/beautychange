#!/usr/bin/env bash
# 폰 안에서 도는 모델(얼굴 점·머리카락·구도)만 떼어 낸 작은 앱을 만든다. 앱 전체는 다른 얼굴 부품(ML Kit)이 애플칩 흉내 폰용을 안 줘서 거기서 못 돌린다.
#   tool/device/mesh_probe/make.sh <만들 폴더>
# 코드는 복사만 한다 — 원본은 apps/mobile. 앱 이름을 같게 해 import 를 그대로 쓴다.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
app=$root/apps/mobile
out=$1
flutter create --project-name beautychange --org com.beautychange --platforms ios -e "$out" >/dev/null
cd "$out"
rm -rf test && mkdir -p assets/models assets/brand integration_test/support
cp "$app"/assets/models/*.tflite assets/models/
cp "$app/assets/brand/face_model.webp" assets/brand/
cp "$app/integration_test/mesh_probe_main.dart" integration_test/
cp "$app/integration_test/support/mesh_check.dart" integration_test/support/
# 거기서 닿는 파일만.
APP="$app" python3 - <<'PY'
import os, re, shutil
app = os.environ['APP']
seen = set()
def go(p):
    if p in seen: return
    seen.add(p)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    shutil.copy(f'{app}/{p}', p)
    for m in re.findall(r"^(?:import|export|part) '([^']+)'", open(p).read(), re.M):
        if m.startswith('package:beautychange/'): go('lib/' + m.split('/', 1)[1])
go('integration_test/mesh_probe_main.dart')
go('integration_test/support/mesh_check.dart')
print(len(seen), 'files')
PY
cat >pubspec.yaml <<Y
name: beautychange
publish_to: none
environment: {sdk: ^3.14.3}
dependencies:
  beauty_engine: {path: $root/packages/beauty_engine}
  edit_core: {path: $root/packages/edit_core}
  flutter: {sdk: flutter}
  flutter_litert: ^4.5.0
  flutter_riverpod: ^3.5.0
  image: ^4.5.0
  material_ui: ^1.14.0
dependency_overrides:
  edit_core: {path: $root/packages/edit_core}
dev_dependencies:
  flutter_test: {sdk: flutter}
  integration_test: {sdk: flutter}
flutter:
  uses-material-design: true
  assets: [assets/models/, assets/brand/]
Y
sed -i.bak 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*/IPHONEOS_DEPLOYMENT_TARGET = 18.0/' ios/Runner.xcodeproj/project.pbxproj
flutter pub get >/dev/null
