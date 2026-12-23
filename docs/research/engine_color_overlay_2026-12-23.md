<!-- 색·글자·스티커·필름 도구 조사 — 2026-12-23, 조사 에이전트 보고 원문 (웹 검색·공식 문서·저장소 확인). 숫자·라이선스는 쓰기 전에 다시 확인. -->

# 숨긴 도구 15개 구현 조사

먼저 저장소에서 확인한 것:
- **저장도 같은 그리기 경로를 써.** `dart_exporter.dart` 가 `ui.PictureRecorder` 와 셰이더로 원본 크기를 그려 JPEG 로 저장해. 그래서 Dart 수식, 셰이더, Canvas 세 곳의 결과가 같기만 하면 미리보기와 저장본이 똑같아.
- **필름 번짐(halation)은 이미 있어.** `live_effects.dart` 에 `Effects.halation` 이 있어 (밝은 곳만 뽑기 → 흐리기 → 화면 섞기).
- **자르기 틀 값은 `{x,y,w,h}` (0~1).** `CropRect` 를 다른 rect 도구에도 쓸 수 있어. 회전만 없어.
- **사진 전체 AI 지우기는 이미 있어.** `ai.eraser` (ADR 0024).

## 1. 커브 (`adjust.curve`)
- **화면:** 정사각 판 위에 옅은 히스토그램을 깔고, 위에 RGB/R/G/B 칩을 둬. 탭하면 점 추가(최대 8개), 끌면 이동, 판 밖으로 끌면 삭제, 두 번 탭하면 초기화. 끄는 동안 위에 확대경과 `입력→출력` 숫자를 띄우고, 잡을 때 `HapticFeedback.selectionClick`. 10대·20대용으로 '부드럽게 / S대비 / 필름 페이드' 같은 빠른 틀을 같이 두면 좋아.
- **곡선:** 점 사이를 Fritsch–Carlson 단조 3차 보간으로 이어. 먼저 기울기(secant) δk 를 구하고, 끝점이 아닌 점의 접선은 (δk−1+δk)/2 로 시작해. δk=0 이면 접선 0. α=m_k/δk, β=m_k+1/δk 라 할 때 α²+β²>9 이면 τ=3/√(α²+β²) 를 곱해 줄여. 이렇게 하면 곡선이 튀어 넘치지 않아.
- **저장:** `{rgb:[[x,y]…], r:…, g:…, b:…}` (0~1).
- **셰이더에 넘기기:** Dart 에서 채널마다 `out_c(i) = master(chan_c(i))` 를 256칸으로 계산해. 이걸 256×1 RGBA8 그림 한 장(`decodeImageFromPixels`, 알파 255)으로 만들어 `setImageSampler(i, lut, filterQuality: FilterQuality.low)` 로 넘겨. 셰이더에선 `texture(uCurve, vec2((v*255.0+0.5)/256.0, 0.5)).r/g/b` 로 읽어.
  - 기본 필터 품질이 `none` 이라 꼭 `low` 를 줘야 칸 사이가 부드럽게 이어져.
  - 계산은 sRGB(감마) 값 그대로 해. 라이트룸 느낌이 이쪽이야.
  - 저장 쪽 Dart 도 같은 256칸 표를 써.

## 2. HSL 8색 (`adjust.hsl`)
- **색 공간:** OkLCh 를 추천해. 밝기를 바꿔도 색상이 덜 변해. 띠 가운데는 OkLCh 색상각으로 다시 정해야 해: 빨강≈29°, 주황≈60°, 노랑≈110°, 초록≈142°, 청록≈195°, 파랑≈264°, 보라≈300°, 자홍≈328°. 이 값은 실측으로 맞춰야 하는 근사값이야.
- **띠 가중치:** 이웃한 두 띠 사이를 선형으로 나눠 합이 늘 1이 되게 하고, smoothstep 으로 경계를 부드럽게 해:
  `t=(h−c_i)/(c_{i+1}−c_i)`, `w_i=1−smoothstep(0,1,t)`, `w_{i+1}=1−w_i`.
  무채색은 `g=smoothstep(0.02,0.08,C)` 로 가려.
- **적용:**
  - 색상: `h += g·Σw·dh·30°`
  - 채도: `C *= 1+g·Σw·ds` (ds −1~1)
  - 밝기: `L += g·Σw·dl·0.12`
  - Oklab→sRGB 로 돌린 뒤 범위를 넘으면 C 를 몇 번 반씩 줄여서 맞춰.
- **넘길 값:** 24개를 `vec4×6` 으로 넘겨.
- **피부 보호:** 주황 띠에는 기존 `skinWeight` 로 상한을 걸어 (ADR 0021 과 같은 방식).

## 3. 자동 보정 (`adjust.auto`)
`kind: macro` 라서 `adjust.basic` 의 op 하나를 만들어 넣는 도구야. 사진을 긴 변 256으로 줄인 그림에서 Dart(isolate)로 계산해.
1. **히스토그램:** 밝기(Rec.709) 히스토그램에서 0.5%·50%·99.5% 지점을 구해.
2. **노출:** `exposure = 50·log2(목표/중앙값)` 을 ±25 안에서 잘라. 이 앱의 노출은 sRGB 에 2^(e/50) 을 곱하는 방식이야. 얼굴이 있으면 얼굴 피부 중앙값을 목표 0.60~0.65 에 맞추는 쪽이 셀카 느낌이 나.
3. **대비:** 범위 <0.85 이면 `contrast=50·(1/범위−1)/0.6` (최대 20). 위 0.5%가 0.9 아래면 highlights 를, 바닥에 붙은 픽셀이 2%를 넘으면 shadows 를 올려.
4. **화이트밸런스:**
   - 밝기 0.15~0.9, 채도 낮음, 피부 아님인 픽셀에 Shades-of-Gray(p=6) 평균을 써. 상위 1% 흰 패치(white-patch) 결과와 반반 섞어.
   - `adjustMatrix` 의 색온도 정의(±20/255)와 색조 정의(±15)를 거꾸로 풀어서 값을 구해. ±15 로 자르고 +3 정도 따뜻하게 치우쳐.
   - 무채색 픽셀이 5% 미만이면 화이트밸런스를 건너뛰어. 노을·네온 사진의 분위기를 죽이지 않게.
5. 모든 값에 `amount/100` 을 곱해.

`editorSupports` 는 지금 macro 도구를 거르고 있어. '분석 → op 만들기' 길을 따로 열어야 해.

## 4. 필름 효과 (`effect.film`)
- **halation:** 기존 것을 재사용해. 시작점을 부드럽게(0.7~0.85) 하고, 흐림을 두 크기(long/150 과 /60)로 섞고, 색을 (1, .3, .08) 쪽으로 물들이면 더 필름 같아.
- **빛샘(`leak`):** 그림 파일 대신 코드로 만드는 걸 추천해. 가장자리에서 주황·빨강 원형 그라데이션을 seed 로 정해 화면 섞기. 라이선스 걱정이 없고 미리보기와 저장이 똑같아.
- **먼지(`dust`):** 이것도 seed 로 고정한 점·머리카락 획을 Canvas 로 그려.
- **'AI 같은' 깨끗함 피하기:** 그레인을 중간 밝기에서 더 세게, seed 는 사진마다 고정.
- **색 반응:** 필름별 색은 `filter.lut` (3D LUT) 몫으로 둬. `filters.yaml effects` 로 'LUT + film' 묶음 틀을 만들어.

## 5. 원근 (`edit.perspective`)
- **화면:** 세로·가로 막대 2개. 끄는 동안 3×3 격자를 띄우고, 0에서 걸림 + 진동. '자동 맞춤' 기본 켬.
- **수식:**
  - 값 v → k=0.25·v. 예를 들어 v>0 이면 위 두 모서리를 (k,0)·(1−k,0) 으로 당겨.
  - 네 점으로 호모그래피 H 를 구해 (8×8 연립방정식, DLT). 역행렬 H⁻¹ 을 Dart 에서 구해 `vec3×3` 으로 넘겨.
  - 셰이더에서 `p=H⁻¹·(uv,1); uv'=p.xy/p.z` 로 샘플해.
  - 빈 모서리가 안 생기게, 휜 사각형 안에 들어가는 최대 직사각형만큼 확대해.
- **주의:** geometry 단계가 얼굴 휘기보다 먼저라서, 얼굴 좌표도 H 로 옮겨야 해. 아니면 보정된 그림에서 얼굴을 다시 찾아.
- `Canvas.transform` 의 원근 행렬로도 그릴 수는 있어. 그래도 가장자리 처리와 '같은 경로' 원칙 때문에 셰이더를 추천해.

## 6. 꾸미기 레이어 (글자·스티커·프레임·날짜·모자이크)
- **패키지:**

  | 패키지 | 버전 | 라이선스 | 판단 |
  |---|---|---|---|
  | `pro_image_editor` | 14.37.0, 2026-12-22 갱신 | BSD-3-Clause | 쓸 수는 있어. 그래도 전체화면 편집기라 우리 op/SSOT·`material_ui` 디자인·저장 경로와 안 맞아 → 통째로 안 씀. 제스처·글자 레이어 코드는 참고만 (가져오면 저작권 고지 포함) |
  | `flutter_painter_v2` | 2.1.1 | MIT | 같은 이유로 직접 만드는 쪽 추천 |
  | `flutter_box_transform` | 0.4.7, 2025-03 이후 갱신 없음 | Apache-2.0 | 회전·스냅을 우리가 원하는 모양으로 하기 어렵다고 봐서 안 씀 |
  | `matrix_gesture_detector_pro` | — | 라이선스 표시 없음 | 쓰지 마 |

- **제스처 (직접 만들기):** `GestureDetector.onScale*` 하나로 처리해. 한 손가락은 이동, 두 손가락은 확대와 회전(`ScaleUpdateDetails.rotation`).
  - 모서리 핸들 하나로 한 손 회전·확대. 스노우·B612 식이야.
  - ✕ 삭제, 복제 핸들도 둬.
  - 가운데 선이나 0/90°에서 ±3°, 8px 안이면 걸리고, 안내선 + 진동.
  - 기울어진 상자에 손가락이 닿았는지는 역회전한 좌표로 판단해.
- **저장:** 기존 rect `{x,y,w,h}` (사진 기준 0~1) 에 회전 `r`(라디안) 키를 선택으로 더해. 예전 값도 그대로 읽혀.
- **글자 그리기:**
  - `TextPainter` 로 기준 폭(예: 1000px)에서 배치한 뒤 `canvas.scale(frameW/1000)` 으로 맞춰. 크기에 상관없이 줄바꿈이 같아서 미리보기와 저장이 같아.
  - `textScaler: TextScaler.noScaling` 으로 기기 글자 크기 설정이 안 끼게 해.
  - 글꼴은 앱에 넣은 것만 써. `google_fonts`(BSD-3) 처럼 실행 중에 받아 오는 건 쓰지 마.
- **한국어 글꼴 (전부 OFL-1.1):** Pretendard (이미 들어 있음, RFN 'Pretendard'), Noto Sans KR. Google Fonts 의 귀여운 글꼴은 하나씩 라이선스 확인이 필요해 (Gaegu, Jua, Do Hyeon, Black Han Sans, Gowun Dodum, Nanum Pen Script, Hi Melody 등).
  - OFL 은 앱에 넣는 건 괜찮지만, 글꼴 파일만 따로 팔면 안 돼.
  - 서브셋을 만들면 '수정'이야. RFN 이 있는 글꼴은 서브셋 파일 이름을 바꾸거나 원본 그대로 넣어.
  - 배민 글꼴이나 Cafe24 같은 회사 글꼴은 OFL 이 아니라 따로 확인해야 해.
- **스티커:** 같은 레이어 구조에 PNG/WebP 그림 파일.
- **얼굴 스티커 / 안경:** 기존 얼굴 찾기(ML Kit)로 두 눈 가운데, 눈 사이 거리, 기울기에 붙이고, 그림 파일 안에 그 기준값을 넣어 둬.
- **프레임:** 테두리형은 `drawImageNine`, 그림형은 비율별 그림(1:1·4:5·9:16).
- **날짜 도장:**
  - 날짜는 EXIF DateTimeOriginal (`image` 4.14.0, MIT) 에서 읽고, 없으면 파일 시각을 써.
  - digicam 스타일은 DSEG7 글꼴 (OFL, RFN 'DSEG'). 주황 #FF8A00 + 같은 글자를 `MaskFilter.blur` 로 한 겹 더 그려 빛나게.
  - 크기는 짧은 변의 3.2%, 여백 4%.
- **모자이크:**
  - 칠한 선(0~1 좌표, 짧은 변 대비 굵기)을 둥근 끝 `Path` 로 만들어.
  - pixel: 칸 크기 = 짧은 변/40 (사진 기준). 사진을 줄인 그림을 `FilterQuality.none` 으로 다시 키워서 `clipPath` 안에만 그려. 셰이더가 필요 없고 저장 결과도 같아.
  - blur: 기존 흐린 그림(`uBlur`)이나 `ImageFilter.blur` 를 같은 clip 안에.
  - 붓 화면: 한 손가락은 칠하기, 두 손가락은 `InteractiveViewer` 이동·확대, 확대경, 붓 크기 막대, 지우개.

## 7. 지우개 · 잔머리 · 헤어라인
- **`edit.eraser` (무료, 기기 안):** 작은 점·먼지만 맡겨. `skin.blemish.manual` 의 패치 엔진을 같이 쓰거나 OpenCV `inpaint` (Telea) 를 써.
  - `opencv_dart` 2.3.3 은 Apache-2.0 이고 photo 모듈을 지원해. 다만 앱이 수십 MB 커져.
  - 칠한 넓이가 짧은 변의 약 5%를 넘으면 [AI 지우기] (`ai.eraser`) 로 넘기는 흐름이 결과도 좋고 매출에도 도움돼.
  - 학습된 모델 후보:

    | 모델 | 코드 라이선스 | 주의 |
    |---|---|---|
    | MI-GAN | MIT | 학습 데이터 Places2·CelebA-HQ 가 비상업 연구용이라 상업 쓰임은 법무 확인 필요 |
    | LaMa | Apache-2.0 | 위와 같음 |

    실행은 `flutter_litert` 4.5.0 (Apache-2.0) 으로 할 수 있지만, 위 데이터 문제 때문에 지금은 보류를 추천해.
- **`hair.flyaway`:** MediaPipe 머리카락 분할(512, Apache-2.0 으로 보이지만 공식 모델 카드에서 라이선스 문구를 확인 못 했어) → 머리 테두리 띠 안에서만 가는 선을 지우고 배경 흐림으로 채우는 방식은 가능해. 그래도 품질 위험이 커서, 출시에선 숨기거나 AI 서버로 돌리는 걸 추천해.
- **`hair.hairline`:** ML Kit 은 이마 윗선(헤어라인) 점을 안 줘. 숨기고 `ai.hair` 나 서버 쪽으로 넘겨.

**추천 순서:** 커브 → HSL → 자동 보정 → 원근 → 모자이크·날짜 → 글자·스티커 레이어 → 필름 → 프레임. 지우개는 작은 점 패치만. 잔머리·헤어라인은 숨기기.

출처:
- https://en.wikipedia.org/wiki/Monotone_cubic_interpolation
- https://bottosson.github.io/posts/oklab/
- https://api.flutter.dev/flutter/dart-ui/FragmentShader/setImageSampler.html
- https://docs.flutter.dev/ui/design/graphics/fragment-shaders
- https://api.flutter.dev/flutter/painting/TextPainter-class.html
- https://pub.dev/packages/pro_image_editor
- https://pub.dev/packages/flutter_painter_v2
- https://pub.dev/packages/flutter_box_transform
- https://pub.dev/packages/opencv_dart
- https://pub.dev/packages/flutter_litert
- https://pub.dev/packages/image
- https://github.com/Picsart-AI-Research/MI-GAN
- https://github.com/advimman/lama
- https://developers.google.com/edge/mediapipe/solutions/vision/image_segmenter
- https://huggingface.co/yolain/selfie_multiclass_256x256/tree/main
- https://github.com/keshikan/DSEG
- https://github.com/orioncactus/pretendard
- https://openfontlicense.org/
- Finlayson & Trezzi, "Shades of Gray and Colour Constancy" (2004)
