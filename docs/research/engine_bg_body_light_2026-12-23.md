<!-- 배경·몸·빛 도구 조사 — 2026-12-23, 조사 에이전트 보고 원문 (웹 검색·공식 문서·저장소 확인). 숫자·라이선스는 쓰기 전에 다시 확인. -->

# 배경·몸·조명 도구 12개를 기기 안에서 구현하는 방법 (조사 보고서)

12개 도구 모두 지금 구조(Flutter fragment shader + ML Kit)에 붙일 수 있습니다. 새로 필요한 것은 사람 영역 마스크(분할)와 몸 관절점 두 가지입니다. 아래 수치와 라이선스는 공식 문서와 pub.dev에서 직접 확인한 것이고, 따로 표시한 곳만 확인하지 못했습니다.

## 0. 지금 코드에서 확인한 것
- 얼굴형 휘기는 `live_warp.frag` 한 번 돌리기로 그립니다. 결과 픽셀이 가져올 원본 위치를 거꾸로 구하고, 옮기기 12개·키우기 3개를 상수 칸(uniform)으로 받습니다. 몸 휘기도 같은 방식으로 셰이더를 하나 더 두면 됩니다.
- `dart_exporter.dart`는 JPEG로만 저장합니다. `bg.remove`를 하려면 PNG(투명 배경) 저장 경로가 따로 필요합니다.
- pubspec에는 지금 `google_mlkit_face_detection ^1.0.3`만 있습니다.
- Flutter 셰이더 제약(공식 문서): 버텍스 셰이더·UBO·compute가 없고 `sampler2D`만 쓸 수 있습니다. 출력은 premultiplied alpha입니다. 여러 단계 처리는 `Picture.toImageSync`로 중간 이미지를 만들어 다음 셰이더에 넘기는 방식입니다. 중간 이미지는 8비트 RGBA라서 정밀도가 필요한 값은 두 채널에 나눠 담아야 합니다.

## 1. 분할(사람 마스크)

| 방법 | 버전·라이선스 | 지원 기기 | 마스크 | 속도 |
|---|---|---|---|---|
| `google_mlkit_selfie_segmentation` | 1.0.3, MIT(플러그인). ML Kit SDK 자체는 Google 약관, 모델은 Apache-2.0 | Android(minSdk 21), iOS 15+ | 0~1 신뢰도. 기본은 입력 크기로 키워서 주고, `enableRawSizeMask`면 원래 크기(약 256×256) | CPU 실시간 20fps 이상. 카메라 흐름 모드 있음 |
| `google_mlkit_subject_segmentation` | 0.3.2, MIT | **Android만** (pub.dev에 "only available for Android" 명시. iOS는 목록에만 있고 동작 안 함). minSdk 24 | 전경 신뢰도 마스크와 사람·물체별 마스크. 가장자리 품질이 가장 좋음 | Pixel 7 Pro 약 200ms, 사진 전용 |
| `mediapipe_vision` (Google 공식) | 0.7.0, Apache-2.0. 모델 SelfieMulticlass 모델 카드에서 Apache-2.0 확인 | Android·iOS 등. Flutter 3.44 이상 필요, 첫 빌드 때 네이티브 라이브러리를 내려받음 | SelfieSegmenter 256²(배경/사람), **Multiclass 256²: 배경·머리카락·몸 피부·얼굴 피부·옷·기타**, HairSegmenter 512² | Pixel 6 기준 Selfie 33ms, Multiclass CPU 218ms / GPU 71ms |
| `face_detection_tflite` | 7.0.3, Apache-2.0 (모델은 MediaPipe Apache) | 전 플랫폼 | 같은 MediaPipe 모델, 출력 256² | — |
| Apple Vision (Swift 플랫폼 채널 약 60줄) | OS 기본 API라 추가 라이선스 없음 | iOS 15+ / 17+ | `VNGeneratePersonSegmentationRequest`는 품질 단계 fast·balanced·accurate, 8비트 마스크. `VNGenerateForegroundInstanceMaskRequest`(iOS 17+)는 사람·동물·물건을 구분 없이 따내고 사람별로 고를 수 있음 | accurate는 느린 편 (수치 미확인) |

Apple Vision 행의 세부 내용은 Apple 문서 페이지 본문을 읽지 못해서 일반 지식 기준입니다. 실제 기기에서 한 번 확인이 필요합니다.

**추천 조합 (iOS 18 / minSdk 29 기준)**
- **사진 편집용 고품질 마스크**
  - Android: subject segmentation
  - iOS: Vision `VNGenerateForegroundInstanceMaskRequest`. 사람만 필요하면 `PersonSegmentation(.accurate)`
  - 둘 다 실패하면 selfie segmentation으로 대체
- **카메라 실시간(`bg.blur` camera q3)**: selfie segmentation 흐름 모드, 256 원래 크기 마스크
- **몸·조명 도구용 부위 구분(선택)**: `mediapipe_vision` + selfie_multiclass. 피부·옷 영역을 알면 휘기를 몸에만 걸고 relight를 피부에만 줄 수 있습니다.
- ML Kit은 이미 얼굴에 쓰고 있어서 같은 약관 조건이고, 추가 법적 부담은 없습니다.

## 2. 배경 흐림·제거·교체

**① 마스크 다듬기: guided filter**
- 256 마스크를 원본 크기로 키울 때 원본 사진을 길잡이로 씁니다 (He 2010, Fast Guided Filter 2015).
- 계산식: `a = cov(I,p)/(var(I)+ε)`, `b = mean(p) − a·mean(I)`, 결과 `q = mean(a)·I + mean(b)`
- 평균(box)은 1/4로 줄인 이미지에서 2~3단계 셰이더로 구합니다. 길잡이 I는 밝기 한 채널이면 충분합니다.
- `bg.remove` edges 값에 따라 ε을 다르게 둡니다. `hair`는 ε 약 1e-4로 머리카락 결을 살리고, `standard`는 약 1e-2로 매끈하게 합니다.

**② 테두리 후광(halo) 막기: 배경만으로 흐리기**
- `B = blur(I·(1−m)) / blur(1−m)` 처럼 마스크를 가중치로 넣어 흐리면 사람 색이 배경으로 번지지 않습니다.
- 사람 뒤 빈 구멍은 pull-push로 채웁니다. 마스크 피라미드를 줄였다가 다시 키우면서 배경 색으로 메웁니다.
- 합성: `out = m·I + (1−m)·B`
- 마스크 경계는 smoothstep으로 1~2px만 부드럽게 하고, 안쪽으로 약간 줄여서(erode) 테두리 끼임을 막습니다.

**③ 렌즈 흐림 느낌(bokeh)**
- 큰 반경은 Dual Kawase 방식(줄이기·키우기 피라미드, ARM SIGGRAPH 2015)으로 싸게 흐립니다.
- 원형 빛망울 모양은 golden-angle 나선으로 32~64번 샘플하는 디스크 흐림으로 냅니다.
- 흐리기 전 밝은 픽셀을 키우고(`c·(1+k·smoothstep(0.8,1,lum))`) 흐린 뒤 되돌리면 빛망울이 생깁니다.
- `amount`는 흐림 반경으로 씁니다. 사람 발밑에서 멀어질수록 반경을 키우면 깊이감이 납니다.

**④ 배경 제거·교체: 색 번짐 없애기**
- Forte 2021 "blur-fusion" 전경 추정을 씁니다.
  - `F̄ = blur(F·α)/blur(α)`, `B̄ = blur(B(1−α))/blur(1−α)`
  - `F = F̄ + α(I − αF̄ − (1−α)B̄)`
  - r=90 한 번, r=6 한 번, 박스 흐림 두 번이라 셰이더로 쉽습니다.
- 참고 코드(Photoroom 저장소)에는 **라이선스 파일이 없어서 복사하면 안 됩니다.** 논문 식만 보고 직접 짜야 합니다.
- 더 정확한 대안은 PyMatting의 multi-level 방식(MIT, Germer 2020)입니다.
- 교체는 `F·α + 새배경·(1−α)` 이고, 새 배경 색에 맞춰 테두리 색을 살짝 섞습니다(light wrap).

**⑤ PNG 투명 저장**
- `ui.Image.toByteData(format: png)` 또는 `rawStraightRgba` + `image.encodePng`
- 셰이더 출력이 premultiplied라서 straight(나누기 α) 변환이 필요합니다.

## 3. 몸 휘기

**관절점 출처**
- `google_mlkit_pose_detection` 1.0.3, MIT, Android·iOS
  - 관절점 33개: 어깨 11/12, 엉덩이 23/24, 무릎, 발목 (번호는 BlazePose 기준 일반 지식이고, ML Kit 문서 표에는 일부만 나와 있음)
  - 모델은 base / accurate. 사진 편집에는 accurate를 씁니다.
  - 관절점마다 화면 안에 있을 확률(inFrameLikelihood)이 있어서, 발목이 화면 밖이면 다리 도구를 끄는 데 씁니다.
- 대안: `mediapipe_vision` PoseLandmarker (Apache-2.0)
- **쓰면 안 되는 것**: 알리바바 FlowBasedBodyReshaping(CVPR 2022)은 비상업 전용입니다.

**셰이더 구조**
- `live_warp.frag` 옆에 `live_body.frag`를 두고 같은 "거꾸로 구하기" 방식으로 갑니다.
- **다리 늘리기 (`band` rect, `amount`)**: 1차원 세로 재배치입니다.
  - 띠 [y0, y1] 안에서 출력 y를 원본 y로 줄여 매핑하고, 띠 아래는 그만큼 밀어 내립니다.
  - 경계는 smoothstep으로 이어서 꺾임을 없앱니다.
  - 기본 띠는 엉덩이 선부터 발목까지입니다.
  - 가로 전체에 똑같이 걸기 때문에 **세로선은 그대로 세로, 가로선도 그대로 가로**입니다. 배경이 휘지 않는 이유입니다. 메이투류 앱의 "키 늘리기"도 이 방식으로 보입니다(추정).
  - 그림이 길어지면 아래를 잘라 원래 크기를 지킵니다.
- **허리 (`amount`)**: 엉덩이·어깨 관절점으로 허리 높이를 정하고, 몸 가운데 축 쪽으로 가로만 옮깁니다.
  - 가중치 = 가로 종 모양 × 세로 종 모양 × 몸 마스크(넓게 흐린 것)
  - 지금 쓰는 `moveSrc` 식을 양쪽 허리선에 하나씩 쓰면 됩니다.
- **어깨 (±)**: 두 어깨 점을 바깥(+) 또는 안(−)으로 옮기는 2개짜리 옮기기에 목 쪽 감쇠를 둡니다.
- **머리 크기 (±)**: 얼굴 중심(이미 있는 FaceGeometry)으로 `scaleSrc`를 쓰고, 반경은 얼굴 높이의 약 1.6배입니다.
- **자동 몸매 (`amount`)**: 다리·허리·어깨·머리를 정해 둔 비율로 묶은 매크로입니다.
- **배경 휨 막기**: 두 단계로 막습니다.
  - (a) 옮기는 양에 흐린 사람 마스크를 곱해 배경에서 0으로 줄입니다.
  - (b) 몸을 줄여 드러나는 배경은 원래 픽셀 대신 2장의 pull-push로 채운 배경판을 씁니다. 사람은 휜 그림, 배경은 휘지 않은 그림으로 합성합니다.
  - 메이투 앱 설명에 "background locked"와 "배경 보호 수동 선택"이 있는데, 사람이 칠한 보호 영역에서 옮기는 양을 0으로 만드는 방식으로 보입니다(추정). 우리도 `edit.eraser`처럼 보호 붓을 둘 수 있습니다.
- **liquify (붓 획 기록, push·bloat·pinch·restore)**
  - 획을 점(dab)으로 쪼개 저장하고, Dart에서 "출력 → 원본" 변위장 M을 격자(예: 긴 변 256)에 Float32로 다시 쌓습니다.
  - 붓 가중치 `w = (1−r²/R²)²` (이미 쓰는 식)
    - push: `M'(x) = M(x − s·w·d)` (d = 붓이 움직인 양)
    - bloat / pinch: `M'(x) = M(c + (x−c)(1 ∓ s·w))`
    - restore: `M' = mix(M, x, s·w)`
  - 셰이더로 넘길 때는 x 변위를 R·G, y 변위를 B·A 채널에 16비트로 나눠 담은 이미지로 보내고, 셰이더가 선형 보간해서 읽습니다.
  - 저장할 때는 같은 획을 원본 크기 격자에 다시 쌓아서 미리보기와 결과가 같게 합니다.
  - 만들 때 GIMP의 GEGL warp 코드는 LGPL이라 **식만 참고하고 코드는 보지 않습니다.**

## 4. 조명 (fragment shader로 가능)

- **lowlight (`amount`)**: LIME(Guo 2017) 간소판
  - 조명 지도 `L = max(R,G,B)`
  - guided filter로 L을 다듬음 (경계 보존)
  - `out = I / pow(max(L, 0.03), γ)`, γ = 0.4~0.8은 amount로 정함
  - 줄인 해상도에서 L의 평균·분산 계산과 노이즈 억제(밝기만 살짝 흐림)를 같이 합니다.
  - 더 가볍게는 Retinex-lite: `log I − log blur(I)` 를 3단계 피라미드로 섞습니다.
- **backlight (`amount`)**: 역광으로 어두운 사람을 살립니다.
  - 사람 마스크 영역의 평균 밝기를 목표(예: 0.45)로 올리는 이득값을 shadows 곡선으로만 적용합니다.
  - 배경은 하이라이트를 눌러 줍니다.
  - 경계는 guided로 다듬은 마스크로 섞어서 후광이 없게 합니다.
- **relight (`direction` 각도, `amount`, 얼굴 범위)**
  - 얼굴 윤곽 타원에서 가짜 법선을 만듭니다: `n = normalize(vec3((p−c)/axes, sqrt(1−|·|²)))`
  - 빛 방향 `l = (cos θ, sin θ, 0.6)`, 밝기 `k = amount·(dot(n,l) − 0.5)`
  - 피부·얼굴 마스크(multiclass 또는 얼굴 타원) 안에서 소프트라이트로 섞습니다. 반대편은 살짝 어둡게 하고 피부 색은 유지합니다.
  - 무거운 학습 모델(라이트 스테이지 계열) 없이 셰이더 한 번이면 됩니다.

## 출처
- ML Kit selfie segmentation https://developers.google.com/ml-kit/vision/selfie-segmentation
- ML Kit pose detection https://developers.google.com/ml-kit/vision/pose-detection
- pub.dev: https://pub.dev/packages/google_mlkit_selfie_segmentation · https://pub.dev/packages/google_mlkit_subject_segmentation · https://pub.dev/packages/google_mlkit_pose_detection · https://pub.dev/packages/mediapipe_vision · https://pub.dev/packages/face_detection_tflite
- MediaPipe Image Segmenter https://developers.google.com/edge/mediapipe/solutions/vision/image_segmenter · multiclass 모델 카드(Apache-2.0 확인) https://storage.googleapis.com/mediapipe-assets/Model%20Card%20Multiclass%20Segmentation.pdf
- Apple Vision https://developer.apple.com/documentation/vision/vngeneratepersonsegmentationrequest
- Flutter 셰이더 제약 https://docs.flutter.dev/ui/design/graphics/fragment-shaders
- Fast Guided Filter https://arxiv.org/abs/1505.00996
- Blur-fusion (식만 사용, 코드는 라이선스 없음) https://github.com/Photoroom/fast-foreground-estimation
- PyMatting (MIT) https://github.com/pymatting/pymatting · https://arxiv.org/abs/2003.12382
- 비상업 전용이라 제외: https://github.com/JianqiangRen/FlowBasedBodyReshaping
- 메이투 "background locked" 설명 https://apps.apple.com/app/id416048305

LIME, Dual Kawase, golden-angle bokeh, MLS 같은 기법은 논문과 발표의 식만 쓰는 것이라 라이선스 문제가 없습니다. 저장소 파일은 하나도 고치지 않았습니다.
