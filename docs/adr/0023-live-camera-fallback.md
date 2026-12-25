# 0023. 네이티브 카메라 엔진 전까지: camera 플러그인 + Flutter 셰이더로 실시간 필터·반짝이

- 상태: 채택 (2026-12-21)

## 맥락

카메라의 원래 설계는 네이티브 GPU 엔진(ADR 0007, `CameraHostApi`)이 미리보기에 필터·보정·얼굴 효과를 그리는 것이다.
그 엔진은 아직 없다 (`Unsupported*Host` → `unsupported`). 그래서 지금 빌드는 카메라 화면이 '쓸 수 없음'만 보인다.
오너 요청(2026-12-21): 필터와 반짝이(글리터)를 카메라 화면에서 바로 보이게.

확인한 사실 (추측 없이 소스·문서):

- 공식 `camera` 플러그인 0.12.2 (BSD-3, flutter/packages): 미리보기와 프레임 받기(`startImageStream`)를 같이 쓸 수 있다.
  Android(CameraX) 프레임은 센서 방향 그대로·전면도 거울이 아니다. `ImageFormatGroup.nv21` 이면 한 덩어리.
  iOS 는 bgra8888 이고 이미 기기 방향대로 돌아 있으며 전면은 거울이다. 줄 끝 여백이 있을 수 있다.
  iOS `takePicture` 는 시스템 셔터음이 난다 (AVCapturePhotoOutput). 프레임 저장에는 소리가 없다.
- `ui.ImageFilter.shader` (Flutter 3.50 dart:ui): **Impeller 에서만** 된다(`isShaderFilterSupported`). 첫 float 칸(vec2)과
  첫 sampler 는 엔진이 넣는다. GLES 도 입력 그림이 위에서 아래로 놓인다 (Flutter 3.47 부터, 그 전엔 뒤집혀 있었다 — 2026-12-25 안드로이드 흉내 폰에서 미리보기가 거꾸로인 것을 보고 셰이더의 뒤집기를 뺐다. docs.flutter.dev/release/breaking-changes/opengles-render-to-texture-top-down).
- Flutter 실행 셰이더는 두 인자 `texture()` 만 쓸 수 있다 (docs.flutter.dev fragment-shaders). 스키아 번역(SkSL)은 sampler 를
  함수 인자로 못 받는다 (impellerc 로 확인).
- 플러그인 Android 매니페스트는 `camera.any` 를 필수 기능으로 넣는다. `required` 는 OR 로 합쳐지므로
  `tools:node="replace"` 로 우리 줄(required=false)을 쓴다 (developer.android.com/build/manage-manifests).

## 결정

- `FallbackCameraEngine(네이티브, 실시간)`: 네이티브를 먼저 열고 `unsupported` 면 `LiveCameraEngine` 으로 연다
  (저장기의 `LiveFallbackRenderEngine` 과 같은 생각). 네이티브 엔진이 붙으면 코드 수정 없이 그쪽으로 간다.
- `LiveCameraEngine` (앱 안, `features/camera/live/`):
  - 미리보기 = 플러그인 미리보기 → `live_camera.frag`(LUT 4면체 보간·강도·피부 변화 상한·스와이프 경계, `filter.frag` 와 같은 식)
    → 비네트·그레인 → 반짝이. 효과·반짝이 그리기는 편집기의 `paintEffects` 를 그대로 쓴다. 빛번짐은 미리보기에서 뺀다.
  - 반짝이 자리: 프레임을 150ms 마다 긴 변 160 으로 줄여 편집기와 같은 고르기(`findSparklesLuma`), 앞 자리와 이어 붙여
    튀지 않게(`trackSparkles`), 점마다 다른 박자로 반짝인다(동작 줄이기면 멈춤). 얼굴 둘레·눈가는 ML Kit 얼굴 윤곽(기기 안).
  - 찍기: **기본은 셔터음 없는 프레임 저장** (CameraConfig.silent) → 비율대로 가운데 자르고 → `DartExporter` 로 같은 필터·효과를
    입혀 JPEG. 고화질 촬영을 켰을 때만 `takePicture` (셔터음은 기기 설정대로 — 우회하지 않는다).
  - 전면은 화면처럼 거울로 저장하고, '보이는 그대로 저장'을 끄면 거울을 풀어 저장한다. 전면 전용 LUT 도 같은 것을 쓴다.
  - 얼굴형·피부 보정·얼굴 효과는 그리지 못한다 → 화면이 그 두 버튼을 숨긴다 (눌러도 안 바뀌는 버튼 금지).
- Impeller 가 아니면 필터 셰이더 없이 미리보기만 보이고, 찍은 사진에는 필터가 입는다.

## 결과

- 이 빌드에서도 카메라가 열리고, 필터 스와이프·강도·반짝이가 실시간으로 보인다. 찍은 사진 = 편집기 저장과 같은 색.
- 시험: `test/camera_live_test.dart` — 프레임 회전·거울·색 변환, 반짝이 따라가기, 조용한 촬영 자르기·거울, 엔진 고르기,
  셰이더 색 = 편집기 LUT 계산(4 단계 안), 경계, 피부 4° 상한 (셰이더를 망가뜨리면 시험이 떨어지는지 확인함).
- **미확인 (실기기 필요)**: 실제 기기에서 Impeller 위 `ImageFilter.shader` 가 플러그인 텍스처에 걸리는지, GLES 에서 LUT 그림의
  y 방향, iOS 전면 미리보기 거울 방향, ML Kit 바이트 입력 좌표, 프레임 처리 속도(초당 프레임), 고화질 사진의 EXIF 방향.
- 남은 일: 네이티브 엔진(얼굴형·피부·얼굴 효과·실제 안경 감지), 미리보기 빛번짐, 실기기 성능 측정.
