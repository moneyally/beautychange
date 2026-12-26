# 0072. 카메라 장면은 폰 코드가 쥐고, 앱엔 작게 줄인 장면만 넘긴다

- 상태: 채택 (2026-12-26, 오너: "성능개선이 필요한 듯 … 렉 걸리는 게 개심하더라", "좀 구체적으로 완성형으로 만들고 계속 다듬어"). [0023](0023-live-camera.md)(실시간 카메라)의 장면 받는 길을 바꾼다. 필터·효과를 그리는 방식(Flutter 셰이더·그림)은 그대로다.
- 확인한 곳: 지금 쓰는 camera 플러그인 안드로이드 소스(`camera_android_camerax` 0.7.6+4, CameraX 1.6.2 — `PreviewProxyApi.java`·`rotated_preview_utils.dart`), CameraX 1.6.2 클래스(javap), 공식 문서 `SurfaceRequest.TransformationInfo`(hasCameraTransform·getRotationDegrees·isMirroring 원문), `CameraInfo.mustPlayShutterSound()`.

## 맥락

- 렉·발열의 원인은 그리기가 아니다. 필터·피부 보정은 이미 그래픽 칩이 카메라 그림에 바로 입힌다(ImageFilter.shader).
- 원인은 **장면을 Dart 로 옮기는 일**이다. 얼굴 효과·반짝이·구도 도우미·동그라미·왔다갔다를 켜면 camera 플러그인이 1080p 장면을 통째로 넘긴다. 한 장에 화면 스레드에서 약 32MB 복사(플러그인이 색 판 셋 + 한 덩어리를 또 보냄), 얼굴 찾기 일꾼에 넘기며 또 3MB. 1초 15~30장이면 수백 MB.
- 그래서 쉬는 동안 받기를 끄고 켜는 꾀(2초마다)를 써 왔는데, 켜고 끌 때마다 카메라 주문을 다시 짠다.
- 플러그인은 장면 크기를 고를 수 없다(받으면 미리보기 크기 그대로). 또 16:9(1920×1080) 로만 열어 3:4 사진은 위아래를 잘라 화각이 좁다.

## 결정

### 안드로이드: 우리 카메라 (`NativeCameraHost`, CameraX 1.6.2 — 플러그인과 같은 판이라 앱이 안 커진다)

- CameraX `Preview` 를 **우리 SurfaceTexture**(그래픽 칩 외부 텍스처)에 붙인다. 우리 GL 스레드가 장면마다:
  1. 바로 세워(회전·거울) Flutter 텍스처(SurfaceProducer)에 그린다 → 앱은 `Texture` 위젯 하나에 지금 셰이더를 그대로 건다.
  2. **앱이 원할 때만**, 원하는 크기로 줄인 장면을 그래픽 칩에서 NV21 로 바꿔 읽어 넘긴다(긴 변 640 = 0.46MB). 앱이 앞 장을 다 쓰고 답해야 다음 장을 보낸다 — 밀린 장면이 쌓이지 않는다.
- 돌리기: 문서 원문대로 `hasCameraTransform` 이면 SurfaceTexture 변환만(카메라가 회전·전면 거울을 이미 적어 둠), 아니면 `getRotationDegrees` 만큼 돌린 뒤 `isMirroring` 이면 거울. 카메라 화면은 세로로만 쓴다(인스타·스노우처럼) → 화면 회전은 따라가지 않는다.
- 비율: 3:4·1:1 은 **4:3 장면(1440×1080 근처)** 으로 열어 화각을 다 쓰고, 9:16 은 16:9 로 연다. 비율 묶음이 바뀔 때만 다시 묶는다.
- 조용한 촬영: 마지막 장면을 **원래 크기로** 그래픽 칩에서 바로 세워 고른 비율로 자르고(거울 풀기 포함) BMP 파일로 쓴다. 앱은 그 파일을 지금처럼 저장기(DartExporter)로 입힌다 → 필터 수식은 그대로 하나.
- 고화질 촬영: `ImageCapture` 를 켰을 때만 묶는다. `CameraInfo.mustPlayShutterSound()` 가 참인 지역에서는 셔터음을 낸다(CameraX 는 스스로 소리를 내지 않는다고 문서에 적혀 있어 우리가 낸다).
- 동영상: `VideoCapture`(Recorder) 를 처음부터 같이 묶어, 꾹 누를 때 미리보기가 끊기지 않게 한다. 전면은 거울 없이 담는다(지금 플러그인과 같다). 소리는 마이크를 허락받았을 때만.
- 초점·밝기: `DisplayOrientedMeteringPointFactory`(화면 기준 0~1 → 센서). 확대: `CameraControl.setZoomRatio`.

### 채널

- 새 Pigeon `NativeCameraHostApi`(열기·닫기·장면 크기·찍기·동영상·초점·확대) 와 `NativeCameraFlutterApi.onFrame`(줄인 NV21 장면, 답이 곧 '다음 장 줘'). 장면 픽셀을 채널로 넘기는 세 번째 예외로 계약 머리말에 적는다(작게 줄인 것만, 한 번에 한 장).
- 앱 쪽은 `CameraSource` 를 하나 더 만든다(`NativeCameraSource`). `LiveCameraEngine` 의 필터·효과·찍기 흐름은 그대로이고, 장면이 이미 바로 서 있고(회전 0·거울 없음 = 아이폰 플러그인과 같은 모양) 작을 뿐이다.
- 기존 `CameraHostApi`(엔진이 필터까지 그리는 계약)는 그대로 둔다 — 필터·피부를 폰 코드로 옮길 때 쓴다(지금은 안 옮긴다: 수식을 세 곳에 두게 된다).

### 아이폰

- 같은 계약으로 AVFoundation(`AVCaptureVideoDataOutput` BGRA, 연결에서 세로·전면 거울) + `FlutterTexture` + vImage 줄이기로 만든다. 시뮬레이터엔 카메라가 없어 GitHub Actions 는 빌드까지만 본다 → **실제 아이폰에서 보기 전까지 아이폰은 지금 플러그인 길을 쓴다**(원격 설정 `native_camera_ios` 기본 꺼짐).

### 고르기와 물러서기

- 안드로이드는 이 길이 기본, 원격 설정 `native_camera_android` 로 끌 수 있다. 열다 실패하면(기기·드라이버) 그 실행 동안 플러그인 길로 물러선다.

## 결과

- 장면 복사: 1초 수백 MB → 수 MB. 받기를 껐다 켰다 하지 않아 카메라 주문도 그대로.
- 3:4 사진 화각이 넓어진다(16:9 에서 자르지 않음). 9:16 조용한 촬영은 1080×1920 그대로.
- 대신 우리 코드가 카메라를 직접 다룬다: 기기마다 다른 회전·거울을 문서 규칙대로 처리하고, 실제 갤럭시에서 앞·뒤·회전·찍기·동영상을 본다(시험용 앱). 확인 전까지 '미확인'.
