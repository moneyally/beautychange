#!/bin/sh
# ML Kit 모델 묶음을 앱에 넣는다 (Xcode 'ML Kit Models' 단계가 부른다. ADR 0037 보탬).
#
# google_mlkit_* 1.x 는 Swift Package Manager 로 바뀌면서 모델 묶음을 앱 타깃이 직접 넣어야 한다. 없으면 빌드는 되는데
# 얼굴·사람 가르기가 실행 중에 조용히 0개이거나 앱이 꺼진다.
#   https://github.com/d-date/google-mlkit-swiftpm (Resource bundles, Linker flags)
#   https://pub.dev/packages/google_mlkit_face_detection (iOS)
# 연결 옵션 -ObjC -all_load 는 Flutter/Debug.xcconfig·Release.xcconfig 에 있다.
#
# 파일은 저장소에 넣지 않고 처음 한 번 받아 MLKitModels/ 에 둔다. 버전은 pubspec.lock 의 google_mlkit_* 가 쓰는
# google-mlkit-swiftpm 버전과 같아야 하고, 지문(sha256)이 다르면 멈춘다.
set -eu
VERSION=9.0.3
BASE=https://github.com/d-date/google-mlkit-swiftpm/releases/download/$VERSION
HERE=$(cd "$(dirname "$0")" && pwd)
STORE=$HERE/MLKitModels/$VERSION
mkdir -p "$STORE"

model() {
  name=$1 want=$2
  if [ ! -d "$STORE/$name.bundle" ]; then
    zip=$STORE/$name.zip
    curl -fsSL --retry 4 --retry-delay 3 -o "$zip" "$BASE/$name.bundle.zip"
    got=$(shasum -a 256 "$zip" | cut -d' ' -f1)
    if [ "$got" != "$want" ]; then
      rm -f "$zip"
      echo "error: ML Kit 모델 $name 의 지문이 달라요 ($got)" >&2
      exit 1
    fi
    rm -rf "$STORE/tmp"
    unzip -oq "$zip" -d "$STORE/tmp"
    mv "$STORE/tmp/$name.bundle" "$STORE/"
    rm -rf "$STORE/tmp" "$zip"
  fi
  if [ -n "${TARGET_BUILD_DIR:-}" ]; then
    into=$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH
    rm -rf "$into/$name.bundle"
    cp -R "$STORE/$name.bundle" "$into/"
  fi
}

# 얼굴 찾기
model GoogleMVFaceDetectorResources a81acdd21b76228981f6332b0e7f2166e297528d756fb0099d98930d58eb51c3
# 사람 가르기 (증명사진)
model MLKitSegmentationSelfieResources dcdc39b62b77979768e4b372c4966d67e5c2eeb7bd2324382e5f6ee79e520c57
model MLKitSegmentationCommonResources c6085cd1542270150f3181476a4c72904fd579c294fa543f365c7970fbc8e085
model MLKitXenoResources 19497565bc3aa35be2aafd4571b64cf001b6d8624768c3a8770af9db9f49ac40
