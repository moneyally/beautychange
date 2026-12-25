#!/usr/bin/env bash
# 동영상 굽기(beauty_engine VideoHost)만 돌리는 작은 앱을 만든다 (ADR 0048). 얼굴 찾기 부품이 없어 금방 구워진다.
#   tool/device/video_probe/make.sh <만들 폴더>
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
out=$1
flutter create --project-name video_probe --org com.beautychange --platforms ios,android -e "$out" >/dev/null
cd "$out"
rm -rf test && mkdir -p assets integration_test
cp "$root/tool/device/video_probe/clip.mp4" assets/
cp "$root/packages/beauty_engine/integration_test/video_probe_test.dart" integration_test/
cat >pubspec.yaml <<Y
name: video_probe
publish_to: none
environment: {sdk: ^3.14.3}
dependencies:
  beauty_engine: {path: $root/packages/beauty_engine}
  flutter: {sdk: flutter}
  path_provider: ^2.1.7
  video_player: ^2.14.0
dependency_overrides:
  edit_core: {path: $root/packages/edit_core}
dev_dependencies:
  flutter_test: {sdk: flutter}
  integration_test: {sdk: flutter}
flutter:
  assets: [assets/clip.mp4]
Y
sed -i.bak 's/IPHONEOS_DEPLOYMENT_TARGET = [0-9.]*/IPHONEOS_DEPLOYMENT_TARGET = 18.0/' ios/Runner.xcodeproj/project.pbxproj
sed -i.bak -e 's/minSdk = .*/minSdk = 29/' -e 's/compileSdk = .*/compileSdk = 37/' android/app/build.gradle.kts
flutter pub get >/dev/null
