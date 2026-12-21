# ADR 0018 — 얼굴형(갸름·작게·턱·V라인·폭·눈 크게): 기기 안 ML Kit 윤곽 + 국소 휘기 셰이더

- 상태: 채택 (2026-12-21)
- 오너 요청: "얼굴 작게·눈 크게 같은 거 ML Kit 으로", "순서대로 완벽하게"

## 배경 (확인한 것)

- 얼굴 점: `google_mlkit_face_detection` 1.0.3 (pub.dev). 윤곽 켜기 `FaceDetectorOptions(enableContours: true)`.
  **윤곽은 가장 눈에 띄는 얼굴 하나만** 오고, 윤곽을 켜면 얼굴도 하나만 찾는다
  (developers.google.com/ml-kit/vision/face-detection/android 'setContourMode'·'enableTracking' 줄).
  윤곽은 얼굴이 200×200 픽셀 이상이어야 잡힌다 (같은 문서 'Input image guidelines').
  얼굴 메시(468점)는 Android 전용이라 안 쓴다.
- 플러그인은 ML Kit 이 준 점을 그대로 넘긴다 (Android `face.getContour(..).points`, iOS `contour.points` — 플러그인 소스 확인)
  → 넘긴 그림의 픽셀 좌표.
- Flutter 는 사진을 풀 때 EXIF 회전을 반영한다 (엔진 `lib/ui/painting/image_descriptor.h` "transformed based on the EXIF
  orientation tag", 엔진 시험 `ExifDataIsRespectedOnDecode`). 웹 검색으로는 확인이 안 돼서 엔진 소스로 확인했다.
- 셰이더 값은 선언 순서대로 `setFloat` 한 칸씩, 샘플러는 따로 0번부터 (docs.flutter.dev/ui/design/graphics/fragment-shaders).
  배열 값은 최근 엔진 변경(#180647)에야 이름으로 넣을 수 있어 쓰지 않는다 → 이름 붙인 vec4 칸 고정.
  `setImageSampler` 기본 샘플링은 가장 가까운 픽셀(`FilterQuality.none`) → 휘기는 `low`(이웃 섞기).
- `impellerc` 로 Metal·GLES·Vulkan 변환 통과 (`--runtime-stage-metal --runtime-stage-gles --runtime-stage-vulkan`).

## 결정

1. **얼굴 찾기는 기기 안에서만** (CLAUDE.md 9장). 우리가 푼 바로 세운 그림(긴 변 1280)을 회전 정보 없는 PNG 로 잠깐 써서
   `InputImage.fromFilePath` 로 넘긴다 — 원본 파일을 넘기면 플랫폼마다 EXIF 를 다르게 다룰 수 있어 좌표가 어긋날 수 있다.
   점은 그림 크기로 나눠 **0~1** 로 저장 → 미리보기(1400)·작은 그림(480)·저장(최대 4096) 어느 크기에도 같은 모양.
2. `FaceStore` 가 사진마다 한 번 찾아 기억한다. 편집기 도구 보이기·미리보기·저장이 같은 결과를 쓴다.
   얼굴을 못 찾으면 얼굴형 도구를 숨기고, 얼굴형 묶음으로 들어왔으면 한 번 알린다(`editorNoFaceToast`).
3. **휘기 = 결과 픽셀이 가져올 원본 위치를 거꾸로 구하기**, 얼굴 하나당 셰이더 한 번 (`shaders/live_warp.frag`, 옮기기 12 + 턱 띠 + 키우기 3 칸 + 윤곽 감쇠).
   - 키우기·줄이기(눈 크게·얼굴 작게): Gustafsson, *Interactive Image Warping* (1993) 4.4.2 — `u = c + (x−c)(1 − (ρ/r − 1)²·a)`.
     |a| < 1 이면 접히지 않는다 (g'(ρ) ≥ 1−|a|). 상한 `maxScaleAmount` 0.9.
   - 옮기기(갸름·V라인·폭·턱): **4.4.1 식을 쓰지 않는다.** 처음엔 4.4.1 로 했는데 실제 사진에서 턱선이 계단처럼 깨지고
     턱 아래가 겹쳤다. 재 보니 옮기는 양이 반경보다 아주 작으면(얼굴형이 그렇다) 원 가장자리 얇은 띠에서 한꺼번에 변해
     휘기 하나만 걸어도 야코비안 행렬식이 음수(접힘)였다. 대신 부드러운 종 모양 `u = x − (1 − ρ²/r²)²·d`.
     기울기 최댓값이 |d|·8/(3√3·r) 이라 |d| < 0.65r 이면 접히지 않는다 → 옮기는 양을 반경의 0.5 배(`maxMoveRatio`)로 막는다.
3-2. **세기·자리 (2차, 오픈소스 기준)**: GPUPixel `src/filter/face_reshape_filter.cc`, CainCamera
   `fragment_face_reshape.glsl`, NDK_OpenGLES_3_0 `FaceSlenderSample.cpp` (셋 다 Apache-2.0 — 수치·방식만 참고, 코드는 안 옮김)이
   옮기는 양을 **얼굴 폭의 2~5%**, 반경 0.25~0.35 폭으로 둔다. 1차는 8% 라 머리카락이 볼로 끌려왔다.
   - 갸름하게: 볼선 세 점(±75·58·40°)을 **가로로만** 안쪽으로, 최대 3.5% 폭 · 반경 0.32 폭.
   - V라인: 턱 옆(±30·18°)을 입 아래 턱 가운데 쪽으로 최대 3% · 반경 0.25 폭. 폭: ±85° 가로 최대 3%.
   - **배경 잠금**: 옮기기마다 얼굴 윤곽 타원 밖에서 0.1 폭 안에 0 으로 줄어든다 — 머리카락·배경·문틀이 안 끌린다
     (앱 후기에서 사람들이 돈 내고라도 원한 기능 '배경 잠금').
   - **턱 길이**: 둥근 범위 대신 아랫입술 아래(ML Kit `lowerLipBottom`, 없으면 높이 20%)~턱 끝만 세로로 최대 5%,
     가로는 턱 가운데 0.2→0.35 폭에서 0, 턱 아래 0.1→0.35 폭에서 다시 0 (입술·목이 안 움직임).
   - 얼굴 작게: 가운데 최대 12% (1차 25%). 눈 크게: 반경 = 눈 폭 × 0.8 (두 눈 사이 절반 이하), 가운데 최대 1.33배.
   - 그림 확인: 가상 인물 사진에서 머리카락 안 끌림·입술 그대로·섞어도 티 안 남 (1차·2차 비교).
4. 얼굴 축은 두 눈을 잇는 선(아래 = 눈에서 턱 쪽) — 고개가 기울어도 턱·볼·눈이 제자리. ML Kit 눈 순서에 기대지 않는다.
   테두리 자리는 얼굴 중심에서 본 각도로, 양옆 두 점을 각도 비율로 잇는다(점 하나만 고르면 기울기에 따라 바뀜).
5. 원본 그림과 필터 그림을 **같은 휘기**로 (필터는 픽셀마다 색만 바꿔 순서가 달라도 같은 색). 막대를 끄는 동안은 작은 그림으로 휜다
   (톤과 같은 `toneSettle` 200ms).
6. 만 14세 미만 상한은 `RenderPlan` 이 이미 적용한 값을 그대로 쓴다 (edit_core 정책 하나).

## 시험

- 식: 반경 밖 그대로·경계 이어짐·방향·순서, 30° 돌린 얼굴 = 똑바른 결과를 돌린 것, 눈 순서 바뀌어도 같음,
  **모든 값 끝까지 올려도 어디에서도 안 접힘**(행렬식 > 0.2), 옮기는 양 ≤ 반경 × 0.5.
- 셰이더 = Dart 식: 픽셀 색에 자기 좌표를 넣은 그림을 휘어 가져온 자리를 비교 (1.6 픽셀 안), 칸 12개·순서·반경 칸.
- 저장 = Dart 식, 얼굴 없으면 그대로, 미리보기 = 저장, 막대 끄는 동안 작은 그림, 편집기 보이기·숨기기·안내.
- 눈 확인: `test_shots/reshape_preview_test.dart` (가상 인물 그림 + 손으로 찍은 윤곽, 결과는 저장소에 안 넣음).

## 남은 것 · 미확인

- **실제 기기**에서 ML Kit 이 도는지, 속도, iOS 설정: 플러그인 1.0 은 SwiftPM 만 — Xcode 에서 `OTHER_LDFLAGS` 에 `-ObjC -all_load`,
  `GoogleMVFaceDetectorResources.bundle` 을 앱 타깃 리소스에 직접 넣어야 한다 (플러그인 README). Android minSdk 21 이상(우리는 29).
- 실제 사람 사진(여러 얼굴형·각도·안경)으로 세기 다듬기. 코·광대·이마·눈 사이·눈꼬리는 윤곽 점이 더 필요해 아직 숨김.
- 얼굴이 둘 이상이면 윤곽은 하나만 온다 → 단체 사진은 가장 큰 얼굴 하나만 바뀐다.
