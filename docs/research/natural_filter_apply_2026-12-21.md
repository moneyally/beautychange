# 필터를 "티 안 나게" 입히기 — 조사와 개선안

- 작성 2026-12-21 · 코드는 읽기만 했음(고친 것 없음)
- 측정 자료: `/tmp/claude-0/s/783295093802/scratchpad/natural_apply/lutstats.txt` (실제 LUT 78개를 직접 풀어 잰 값), 측정 스크립트 `/tmp/claude-0/s/783295093802/scratchpad/lutstats.py`, MST 계산 `/tmp/claude-0/s/783295093802/scratchpad/mst.py`
- 표기: **[확인]** = 코드나 출처에서 직접 봄 · **[측정]** = 이번에 직접 계산 · **[제안]** = 내 설계(출처 없음, 시험으로 정해야 함) · **[미확인]**

---

## 0. 한 줄 결론

지금 방식(33³ 사면체 LUT, 16비트, sRGB 에서 강도 섞기, OkLCh 피부 보호)은 뼈대가 맞다. "티"를 만드는 건 섞는 공간보다 **① 피부를 거의 원래대로 '되돌려서' 얼굴만 장면과 따로 노는 것, ② 피부색 물건(나무·모래·음식·노을)까지 보호되고 정작 입술·볼은 무방비인 것, ③ 하이라이트·검정·진한 색이 레시피 단계에서 잘리는 것, ④ 사진과 상관없이 같은 강도로 얹는 것, ⑤ 미리보기 경로의 8비트 다중 양자화(디더 없음)** 다.
이 중 ①·③은 **LUT 에 굽는 것만으로**(런타임 식 그대로, 세 곳 식 안 바뀜, GPU 비용 0) 고칠 수 있다. 이게 가장 먼저 할 일이다.

---

## 1. 지금 방식 (코드로 확인)

### 1.1 굽기·검사 — `tool/lib/src/lut/`
- `recipe.dart:44-50` `Recipe.apply`: 연산을 차례로 적용하고 **연산마다 `clampRgb`(채널별 0~1 자르기)** (`:47`). [확인]
- `recipe.dart:144-154` saturation: 선형광에서 `y + (l − y)(1+s)` → 음수·1 초과가 나오면 위의 채널별 자르기로 잘림. [확인]
- `recipe.dart:138-143` fade: `a + c(1−a)` (검정 띄우기, 0~0.15). [확인]
- `recipe.dart:233-244` `protectSkin(input, output, amount)`: HSV 색상 30°±(18~28°)·채도 0.015~0.85·명도 0.02↑ 가중치 `w` × amount → OkLCh 에서 **밝기는 필터 결과 그대로, 채도·색상을 원래 피부 쪽으로 `w` 비율만큼 되돌림**. [확인]
- `lut3d.dart:68~` `Lut3D.sample` 사면체 보간, 16비트 PNG 띠(가로 size², 세로 size). [확인]
- `verify.dart:72-152` `verifyLut`: `intensity` = **후면 기본 강도 한 값만** (`lut_commands.dart:66-73`, `check/checks.dart:463-470`). 섞기는 sRGB 선형 보간(`:81-88`), 피부 샘플은 `protectSkin(input, apply(input), skinProtect)` = **섞은 뒤 보호**(`:98`, 마스크 1 가정). 회색 11단계 ΔE2000(`:133-144`), 검정 들뜸(`:145-149`), 16비트 여부(`:150`). [확인]
- `ssot/quality_gates.yaml:19-28` filters: 피부 색상 5°, 채도 15%, 피부 L* 97, 회색 ΔE 2, **검정 40/255**. `eval_set: [... backlight, indoor, night, sky, food]` 은 **선언만 있고 검사 코드에서 안 씀**(grep 결과 사용처 없음). [확인]
- 전면 전용 LUT(`portrait_cream_front`)를 따로 검사하는 코드는 못 찾음. 전면 강도(후면×0.8)로 다시 재는 것도 없음. [확인 — 못 찾았다는 뜻]

### 1.2 GLSL — `packages/beauty_engine/shaders/filter.frag`
- `:143-148` `applyFilter`: `graded = LUT(src)` → `mixed = mix(src, graded, intensity)` (sRGB) → `protectSkin(src, mixed, skin × mask)`. **섞기 → 보호** 순서. [확인]
- `:130-141` protectSkin = recipe.dart 와 같은 식. `:15-16` 피부 마스크 `uSkinMask`(selfie_multiclass 얼굴·몸 피부). [확인]
- `:98-100` `pow(x, 3.0)` — x 가 음수면 GLSL 에서 정의되지 않음(NaN). HANDOFF 11번에 이미 올라 있음. [확인]
- 지금 이 셰이더를 실제로 돌리는 네이티브 호스트는 없음(엔진 `Unsupported*Host`, ADR 0007 Rust 엔진 예정). 사용자가 보는 건 아래 1.3 이다. [확인]

### 1.3 앱 미리보기·저장 — `apps/mobile/lib/features/editor/live/` (ADR 0016)
- `live_photo.dart:16-29` `LutCache`: LUT PNG 를 읽고 **`withSkinProtect(skin)` 로 피부 보호를 LUT 칸마다 미리 구움**(마스크 없음 → 색 범위 가중치만). [확인]
- `live_math.dart:54-74` `withSkinProtect`, `:77-121` 사면체 보간, `:126-142` `applyLutRgba` = 강도 섞기 + **8비트로 반올림해서 저장**(디더 없음). [확인]
- `live_photo.dart:67-72` `bakeLut(..., amount = 1)` → 강도 1 로 구운 그림을 만든 뒤, `_paintRotated`(`live_photo.dart:104-135`, 알파는 `:129`)에서 원본 위에 **`Paint.color` 알파 = 강도**로 겹쳐 그림 → 슬라이더는 즉시 반영. 즉 **보호 → 섞기** 순서(filter.frag·verify 와 반대). ADR 0016 '알려진 차이'에 적혀 있음. [확인]
- `live_color.dart:83-99` `skinColorWeight`·`protectSkin` = recipe 와 같은 식. `shaders/live_tone.frag:22-42` 도 같은 피부 가중치(피부 보정용). [확인]
- **`edit_core` 에는 픽셀 식이 없음** — 필터 목록·강도(`filter_def.dart:82-90`)만. CLAUDE.md 의 "세 곳(recipe / edit_core / GLSL)"은 실제로는 **recipe+verify / 앱 live(Dart) / filter.frag(+ 미래 Rust 엔진)** 이다. [확인]

### 1.4 효과(그레인·비네트·할레이션)
- `ssot/tools.yaml:243-246`, `filters.yaml` `effects` 에 이름·값만 있고 **픽셀 구현은 아직 없음**(셰이더·Dart 어디에도 없음). [확인]

---

## 2. 측정으로 본 부족한 점 [측정]

### 2.1 피부 가중치가 고르는 색 (recipe/live 같은 식)
`mst.py` 로 Monk 10단계와 흔한 비피부색을 넣어 봤다 (비피부색 값은 내가 고른 예시색).

| 색 | HSV h | 피부 가중치 w | OkLCh h |
|---|---|---|---|
| MST1~10 | 17.7~40.0° | **전부 1.00** | 43.6~84.6° |
| 나무 #8B5A2B | 29.4° | **1.00** | 62.2° |
| 모래 #D9C29A | 38.1° | **1.00** | 81.4° |
| 노을 하늘 #F4A261 | 26.5° | **1.00** | 57.9° |
| 주황 음식 #E07B39 | 23.7° | **0.78** | 50.8° |
| 입술(장미) #C2626B | 354.4° | **0.00** | 15.5° |
| 입술(빨강) #B5333C | 355.8° | **0.00** | 21.5° |
| 볼 터치 #E8A3A0 | 2.5° | **0.01** | 21.9° |

- 좋은 점: 어두운 피부(MST 8~10)도 빠짐없이 1.0. 
- 문제: **미리보기(마스크 없음)에서는 노을·모래·나무·음식도 필터를 거의 안 먹음**(skin_protect 85~100). 반대로 **입술·볼은 가중치 0** → 마스크가 있어도(`w = 색 × 마스크`) 필터가 입술 색을 그대로 바꿈. 차가운 필터면 얼굴은 원래색, 입술만 보라 쪽으로 감 → 어색함의 직접 원인.

### 2.2 '되돌리기' 식이 만드는 오려 붙인 얼굴 [측정+추론]
skin_protect 90~100 이면 피부의 색상·채도가 필터 전과 거의 같다(`b.h + dh·w`, w≈0.9~1). 장면 전체는 따뜻하게(또는 차갑게) 바뀌는데 얼굴만 원래 색이면 조명과 피부가 따로 논다. HANDOFF 의 "skin_protect: 100 필터는 어떤 색이든 통과" 지적과 같은 뿌리다 — 검사가 통과하는 게 아니라 검사할 게 없어진 것.
Apple 도 스타일이 피부를 "따로 처리"하되 화면 전체 색도 약하게 함께 움직인다고 DXOMARK 가 실측했다("the undertone modified not just the skin tones, but also had a global impact on colors in the image to a lesser extent", "no significant impact on the face brightness") — 피부를 완전히 고정하지 않고 **작게 따라가게** 하는 쪽이다. [확인: DXOMARK]

### 2.3 LUT 자체의 잘림 (`lutstats.txt`, 33³ 격자 전체 기준)

| 지표 | 값(예) | 뜻 |
|---|---|---|
| 채널이 0 으로 눌림(원본은 모든 채널 > 0.03) | film_slide **45%**, digicam_ccd 35%, digicam_cyber 21%, food_fresh·mood_fresh 14~18%, tone_vivid 12%, season_summer 16% | 진한 색(하늘·꽃·옷)이 평평해지고 색상이 틀어짐 = 레시피 saturation(선형광)+연산마다 채널 자르기 탓 |
| 채널이 1 로 날아감(원본 < 0.97) | night_neon 8%, mood_y2k 7.7%, digicam_bluish 7.2%, food_bright 6.6% | 밝은 색이 하얗게 뜸 |
| 회색 램프 기울기 최소 | bw_highkey·portrait_milk·food_bright **0.00** | 맨 위 칸이 평평 → 흰 옷·하늘 결 사라짐 (food_bright 는 250→255 로 흰색 잘림) |
| 검정(0,0,0) 출력 | film_expired 27.8, mood_dreamy 27.7, mood_lavender 25.7, digicam_cyber 25.0 (/255) | 게이트 40 이라 전부 통과하지만 '회색으로 뜬 검정' 범위 |
| 강도 100% 평균 ΔE76 (격자 전체) | sparkle_glasses 1.1 · portrait_neutral 2.0 … film_expired·mood_rainy 16.1 · portrait_milk 15.4 | 같은 슬라이더 값이 필터마다 체감 세기가 10배 넘게 다름 |

※ 격자 전체에는 실제 사진에 드문 극단색도 있어 비율이 실제보다 크게 나온다. 사진 세트로 다시 재야 한다(아래 4.8).

### 2.4 섞는 공간 차이 (강도 50%, 같은 LUT, 격자 전체 최댓값 ΔE76)
- 인물·데일리 필터: sRGB 섞기 vs OkLab 섞기 **0.15~3.0**, vs 선형광 섞기 0.13~2.7 (portrait_neutral 0.15, portrait_rosy 0.91, daily_clear 2.8).
- 색이 크게 바뀌는 필터: film_cine 11.3, mood_rainy 8.2, film_expired 7.8, 흑백 22~27.
→ **인물 필터에선 섞는 공간을 바꿔도 거의 안 보인다.** 섞기 공간 교체는 우선순위가 낮다(4.6).

### 2.5 미리보기 경로의 양자화
`applyLutRgba` 출력이 8비트 → 알파 합성(레이어 비트 수 [미확인]) → 톤 셰이더 → JPEG. 디더가 없어서 하늘 같은 완만한 그라데이션에 중간 강도로 걸면 계단이 생길 조건이다. 16비트 LUT 의 이점이 미리보기·저장에서 사라진다. 실제 띠가 보이는지는 실기기 [미확인].

### 2.6 세 곳 식이 이미 다름
- 순서: filter.frag·verify = 섞기→보호, live = 보호(구움)→섞기.
- 마스크: filter.frag = 피부 마스크 × 색 가중치, live = 색 가중치만.
- 검사 강도: 기본 강도만. 사용자가 100 까지 올렸을 때·전면(×0.8)일 때는 안 잼.

---

## 3. 조사 결과 (출처)

1. **섞는 공간**: sRGB 섞기는 "지각에도 빛의 물리에도 맞지 않는다", 반대색을 섞으면 어둡고 파래진다. 선형광 섞기는 빛 섞기(흐림·축소·투명)에 맞고, 지각 균등 섞기는 밝기·색이 고르게 변한다 — Björn Ottosson, *How software gets color wrong* (https://bottosson.github.io/posts/colorwrong/). OkLab 은 채도 올리기·섞기에서 색상·밝기를 유지하려고 만든 공간 (https://bottosson.github.io/posts/oklab/, 코드 **public domain 또는 MIT**).
2. **밝기·색만 입히기**: W3C Compositing 의 `Color`·`Luminosity` 비분리 혼합 = `SetLum(Cs, Lum(Cb))` / `SetLum(Cb, Lum(Cs))` + `ClipColor` (https://www.w3.org/TR/compositing-1/). 식은 표준이라 그대로 써도 되지만, 이 Lum 은 감마 값에 0.3/0.59/0.11 가중치라 지각 밝기와 어긋난다 → 우리는 OkLab L 로 같은 생각을 구현하는 게 낫다 [제안].
3. **색역 밖 처리**: 채널별 자르기 대신 OkLCh 에서 밝기·색상을 지키며 채도를 줄이는 색역 자르기, 기본값은 "adaptive L0, α = 0.05" (https://bottosson.github.io/posts/gamutclipping/, 코드 **MIT**, © 2021 Björn Ottosson).
4. **피부·부위 마스크**: Lightroom 사람 마스크는 얼굴 피부·몸 피부·입술·눈썹·치아 등을 따로 만들고, Adaptive Portrait 프리셋이 이 마스크를 자동으로 씀 (https://www.adobe.com/learn/lightroom-cc/web/ai-portrait-mask-lightroom, https://photofocus.com/software/adobe/using-adaptive-presets-for-portraits-in-adobe-lightroom-classic/). Apple Photographic Styles 는 "사진의 다른 부분에서 특정 색을 지능적으로 조절"(https://support.apple.com/en-is/guide/iphone/iph629d2cd37/ios), 피부 위주지만 전체 색도 약하게 바뀜(DXOMARK, https://www.dxomark.com/feature-focus-diving-into-the-apple-iphone-16-series-undertones-functionality). **Apple·Adobe 모두 내부 식은 공개 안 함 [미확인]. 메이투·스노우·B612 의 필터 피부 보존 방식은 공개 자료를 못 찾음 [미확인]** (메이투는 분할 마스크 기술이 있다는 소개만: https://mtlab.meitu.com/?lang=en).
5. **마스크 정보**: MediaPipe SelfieMulticlass(256×256) 범주 = 배경·머리·몸 피부·얼굴 피부·옷·기타. 입술이 따로인지 문서에 없음 [미확인] (https://developers.google.com/edge/mediapipe/solutions/vision/image_segmenter). ML Kit 얼굴 윤곽은 윗입술 위 11점·윗입술 아래/아랫입술 위/아랫입술 아래 각 9점, 볼 가운데 1점씩 (https://developers.google.com/ml-kit/vision/face-detection/face-detection-concepts) — 앱은 지금 `lowerLipBottom` 만 받음(`mlkit_face_locator.dart:42`).
6. **마스크 가장자리**: Guided filter — 원본을 길잡이로 마스크를 경계에 맞춰 다듬음, 상자 필터만 써서 O(N), 반경과 무관 (He·Sun·Tang, https://people.csail.mit.edu/kaiming/publications/pami12guidedfilter.pdf). 저해상도에서 계수를 구해 키우면 O(N/s²) (Fast Guided Filter, https://arxiv.org/abs/1505.00996).
7. **장면 따라 자동**: Image-Adaptive 3D LUT — 작은 CNN 이 축소 그림을 보고 기본 LUT 몇 개의 가중치를 내서 사진마다 LUT 를 섞음 (Zeng 외, IEEE TPAMI 44(4), https://arxiv.org/abs/2009.14468, 코드 https://github.com/HuiZeng/Image-Adaptive-3DLUT **Apache-2.0** 확인). AdaInt(https://arxiv.org/abs/2204.13983, 코드 ImCharlesY/AdaInt **Apache-2.0** 확인). 색온도 추정 McCamy(1992) 3차식 — 분모 부호가 출처마다 달라 원문 확인 필요 [미확인] (https://colour.readthedocs.io/en/latest/_modules/colour/temperature/mccamy1992.html).
8. **LUT 보간**: 사면체는 회색축을 네 점만으로 보간해 회색이 덜 틀어짐, OCIO 개발 토론에서 삼선형→사면체로 회색 램프 문제가 사라졌다는 보고 (https://groups.google.com/g/ocio-dev/c/UyPlerRNkUs, https://blogs.mathworks.com/steve/2006/11/24/tetrahedral-interpolation-for-colorspace-conversion/, Kasson 외 1995 J. Electronic Imaging 4(3) — 원문 수치는 [미확인]). → 우리는 이미 사면체.
9. **디더**: 8비트로 내릴 때 삼각 분포 잡음 `floor(x + hash1 + hash2 − 0.5)` (범위 [−0.5, 1.5) LSB)가 균일 잡음보다 고르게 띠를 없앰, 가우스는 이득 없음 — Mikkel Gjøl(Playdead), *Banding in Games* (https://loopit.dk/banding_in_games.pdf).
10. **그레인**: AV1 필름 그레인 `Y′ = Y + f(Y)·G`, f 는 밝기별 표준편차를 나타내는 **구간 선형 함수**(256칸 표), 0 밝기에서 0 (Norkin·Birkbeck, DCC 2018, https://norkin.org/pdf/DCC_2018_AV1_film_grain.pdf). 코드는 libaom(BSD-2) 이지만 우리는 식만 쓰면 됨.
11. **할레이션**: 반사광에서 파랑·초록이 걸러져 빨강~주황, **밝은 부분 경계**에 생기는 효과(전체 글로우 아님), "작은 번짐은 자연스럽고 과하면 결함" (Dehancer, https://blog.dehancer.com/articles/halation/).
12. **비네트**: 자연 주변광 감소 ≈ cos⁴(입사각), 15°에서 약 87%, 30°에서 약 56% (https://en.wikipedia.org/wiki/Vignetting).
13. **"필터 티" 원인 (사용자 말)**: 저장소 조사 `docs/research/retouch_reviews_2026-12-21.md` — "0으로 놓아도 지나치게 과하네요", "필터가 너무 찐하게", 자연스러움 높은 앱 = 소다·푸디, 사용자가 잘 쓰는 강도 20~40, "무보정처럼 보이는 보정"이 유행. LUT 영상 쪽 조언: 마음에 안 드는 부분이 바뀌면 결국 강도를 낮추게 된다, 피부는 벡터스코프로 색 틀어짐을 본다(Fstoppers — 검색 요약으로만 봄, 본문 열람 실패 [미확인]).

---

## 4. 개선안

### 원칙 — "원본과 LUT 결과만의 함수면 LUT 에 굽는다"
`f(src, LUT(src))` 꼴(하이라이트 보호, 채널 잘림 대신 색역 자르기, 밝기 변화 비율, 피부 변화 상한)은 **굽는 단계(recipe.dart)에서 LUT 안에 넣으면** 런타임 식(섞기·셰이더)은 그대로다. 세 곳 동기화 부담 0, GPU 비용 0, 기존 `lut verify` 가 그대로 잰다. 런타임에 남겨야 하는 건 강도 `t`, 마스크, 사진 통계, 디더, 질감 효과뿐이다.

### 우선순위 표

| # | 개선 | 효과 | 바뀌는 곳 | GPU/CPU | 우선 |
|---|---|---|---|---|---|
| 4.1 | 피부: '되돌리기' → '변화 상한(부드러운 자르기)' + 색역 자르기 | 얼굴이 장면 빛을 조금 따라감, 오려 붙인 느낌 제거 | recipe/verify(A) + 런타임 보호식(B·C) 또는 4.2 와 함께 굽기 | 0 (구우면) | P0 |
| 4.2 | 런타임 식 통일: `g = mix(LUT(src), LUTskin(src), m); out = mix(src, g, t)` | 세 곳 순서 통일, 셰이더에서 OkLCh 계산 제거 | A·B·C 전부 | LUT 2장 읽기, OkLCh 없음 → 지금보다 쌈 | P0 |
| 4.3 | 레시피 채널 자르기 → OkLCh 채도 + 끝에 한 번 색역 자르기 | 진한 하늘·꽃·옷 평평해짐·색상 틀어짐 제거 | A 만 (LUT 다시 굽기) | 0 | P0 |
| 4.4 | 하이라이트·검정 보호(톤 가드) 굽기, 필터별 값 | 흰 옷·하늘 날림, 회색 검정 줄임 | A + filters.yaml 필드 | 0 | P1 |
| 4.5 | 얼굴 마스크(ML Kit 윤곽, 가장자리 다듬기)로 피부 보호 범위 한정 + 입술·볼 부분 보호 | 나무·모래·노을 보호 오판 제거, 입술 색 유지 | B(새 셰이더), C(이미 마스크), A(입술 샘플) | 마스크 1장 그리기·흐림 | P1 |
| 4.6 | 미리보기 섞기를 셰이더로 + 마지막 디더 | 8비트 계단 제거, 4.5 마스크를 픽셀마다 | B | 텍스처 3장 읽기 + 해시 | P1 |
| 4.7 | 장면 따라 자동 기본 강도 | 따뜻한 사진+따뜻한 필터 과함 방지 | edit_core(순수 함수) + B 통계 + filters.yaml 설명값 | 64×64 통계 1번 | P2 (오너 결정) |
| 4.8 | 검사 강화: 100%·전면 강도, 장면 샘플(eval_set), 램프 매끄러움, 채널 잘림, 체감 세기 | 위 개선이 계속 지켜짐 | A + quality_gates.yaml | 0 | P0~P1 |
| 4.9 | OkLab 에서 섞기 (선택) | 강한 색 필터의 중간 강도가 고르게 | A·B·C | 픽셀당 OkLab 변환 2번 | P3 |
| 4.10 | 그레인·비네트·할레이션 '티 안 나는' 식 | 효과 구현 시 기본 틀 | B·C (새 단계) | 효과당 1~2 패스 | P2 (구현 때) |

---

### 4.1 피부: 되돌리기 대신 '변화 상한' [제안, 근거 2.2·3.4]

지금: `C' = Cg + (Cs − Cg)·w`, `h' = hg + Δh·w` (w≈0.9~1 이면 원래 색).
바꿀 식 (OkLCh, `s` = 원본, `g` = 필터 결과):

```text
w     = skinColorWeight(s) * amount                 // 지금과 같은 가중치
dh    = hueDelta(s.h, g.h)
dC    = g.c - s.c
hw    = smoothstep(0.010, 0.030, s.c)               // 무채색 가까우면 색상 각도 무시 (MST1 C=0.015)
Hm    = 4.0                                         // 도: 게이트 5° 아래로
Cm    = 0.12 * max(s.c, 0.02)                       // 게이트 15%(Lab C*/max(C*,20))를 OkLCh 로 옮긴 값 — 시험으로 맞출 것
dh2   = mix(dh, Hm * tanh(dh / Hm), w * hw)          // 작은 변화는 거의 그대로, 큰 변화만 눌림
dC2   = mix(dC, Cm * tanh(dC / Cm), w)
L2    = min(g.l, skinLmax)                          // 피부 L* 97 게이트를 OkLab L 로 (값은 시험으로)
out   = gamutClipAdaptiveL0(OkLCh(L2, s.c + dC2, s.h + dh2), alpha = 0.05)   // Ottosson, MIT
```

- 효과: 필터가 피부를 2° 움직이면 그대로 2°, 20° 움직이면 4° 근처에서 멈춤 → 얼굴도 장면 빛을 **조금** 따라가고 게이트는 지킴.
- `tanh` 대신 `x / sqrt(1 + (x/m)²)` 도 됨(GLSL·Dart 모두 쉬움).
- 마지막 `clamp` 대신 색역 자르기: 피부 밝기를 그대로 두고 채도만 줄여 색상 유지 (지금 `clampRgb` 는 채널별이라 색역 밖에서 색상이 틀어짐).
- 바뀌는 곳: `recipe.dart:233` `protectSkin`, `live_color.dart:92`, `filter.frag:130`. 4.2 를 같이 하면 런타임엔 이 식이 **없고 LUT 안에만** 있게 된다.
- 시험: `verify` 에 **`skin_follow_ratio`**(측정만, 처음엔 게이트 X): 회색에서 본 필터 색 방향(Δa,Δb)과 피부 샘플 변화 방향의 내적 비율. 0 이면 '얼굴만 안 바뀜'. 목표 0.2~0.5 [제안]. 기존 5°/15% 게이트는 **skin_protect 100 필터도 실제로 걸리게** 된다(지금은 되돌려서 항상 0).

### 4.2 런타임 식 통일 — 'LUT 두 장 + 마스크 보간' [제안]

```glsl
// 굽기: G = guard(recipe(c))  (4.3·4.4),  Gs = skinLimit(c, G(c), skin_protect)  (4.1)
// 런타임 (filter.frag / live 셰이더 / verify 모두 같은 식)
vec3 g   = mix(sampleLut(uLut, src), sampleLut(uLutSkin, src), m);   // m = 피부·얼굴 마스크 0~1, 없으면 1
vec3 out = mix(src, g, t);                                           // 강도, 지금처럼 sRGB
```

- 지금 live 가 하는 '보호 구워 넣고 섞기'를 정답으로 삼고 filter.frag·verify 를 거기에 맞춤. 셰이더에서 OkLCh·HSV 계산(`filter.frag:82-141`)이 통째로 빠져 **더 싸짐**, `pow` 음수 NaN 문제(`:98-100`)도 같이 사라짐.
- 마스크 보간은 `protect(amount × m)` 와 정확히 같지 않음(w 에 대해 비선형). 마스크 1 과 0 에서는 정확히 같고, 경계에서만 조금 다름 → 경계는 4.5 의 다듬은 마스크라 눈에 안 띔 [추론].
- LUT 파일: `{id}_v{n}.png` 에 띠 한 줄(세로 33) 더 붙이거나 `_skin` 파일 추가. 팩 크기 2배(필터당 수십 KB → 2배) — `install_size_mb_max 80` 안에서 여유 [확인 필요: 현재 팩 크기].
- 바뀌는 곳: verify.dart `:98` 순서, filter.frag `:143-148` + 바인딩 1개, live_photo `LutCache`(두 표), filters.yaml 머리말, ADR 0004(“LUT 에 굽지 않는다”를 뒤집음 — **ADR 개정 필요, 오너 결정**). ADR 0004 가 굽지 않은 이유("33³ 격자에서 어두운 피부 주변 칸은 다른 색이라 보간이 섞인다")는 `Gs` 를 따로 두고 마스크로 고르면 피부 밖 칸에는 영향이 없어서 대부분 풀림. 단 어두운 피부 칸 보간 오차는 측정 필요: MST8~10 을 33³ 보간한 `Gs` vs 정확 계산 차이 ΔE2000 ≤ 0.5 를 시험으로 [제안].
- 시험: 같은 입력 격자(33³ + 무작위 1만 점)를 verify 식 / live `applyLutRgba` / filter.frag(셰이더 교차 시험)으로 돌려 1/255 안 (지금 있는 '값 대조' 시험 확장).

### 4.3 레시피: 채널 자르기 → 색역 자르기 [제안, 근거 2.3·3.3]

- `recipe.dart:47` 연산마다 `clampRgb` → **연산 사이에는 자르지 않고**(실수 범위 유지) 마지막에 한 번 OkLCh 색역 자르기.
- `saturation`·`vibrance`(`:144-163`): 선형광 RGB 확장 대신 OkLCh 채도 곱 `C' = C·(1+s)` → 마지막 색역 자르기. 색상·밝기 유지(Ottosson OkLab 글의 용도와 같음).
- 효과: `lutstats.txt` 의 '채널 0 눌림' 45%(film_slide)·35%(digicam_ccd)·12%(tone_vivid) 같은 값이 크게 줄 것으로 예상 [미확인 — 다시 구워서 재야 함]. 하늘 파랑·꽃 빨강의 결이 남음.
- 세 곳: **A 만**(LUT 재생성·sha256 갱신·버전 minor↑). 런타임 0.
- 시험(새 게이트, 4.8): `channel_crush_pct_max`.

### 4.4 톤 가드: 하이라이트·검정 보호 굽기 [제안]

```text
s = OkLab(src), g = OkLab(G)
// 하이라이트: 이미 밝은 곳은 더 밝히지 않고 색도 덜 바꿈
room = 1 - smoothstep(0.82, 1.00, s.L)
if (g.L > s.L) g.L = s.L + (g.L - s.L) * mix(1, room, guard.hi)
g.ab = s.ab + (g.ab - s.ab) * mix(1, room, guard.hi_color)
// 검정: 들뜸 상한 (fade 를 의도한 필터는 guard.black = 0)
lift = max(g.L - s.L, 0) * (1 - smoothstep(0.05, 0.20, s.L))
g.L  = g.L - max(lift - guard.black_max, 0)
```

- `filters.yaml` 에 필터별 `guard: {hi: 0~1, hi_color: 0~1, black_max: OkLab L}` (생략 시 카테고리 기본값: 인물·데일리 = 켬, 필름·흑백·디카 = 끔). 의도한 효과(food_bright 의 날린 흰색, bw_highkey)는 끄면 됨.
- 세 곳: **A 만**. SSOT 필드 추가 → `ssot.dart:348` 허용 키·`filters.g.dart` 생성.
- 시험: 장면 샘플(4.8) '흰 옷'(L* 92~98 회색 무늬) 출력 L* 상한·대비 보존, '하늘 그라데이션' 기울기, 검정 들뜸 — 인물·데일리 카테고리 `black_lift_rgb_max` 16 [제안] (지금 40 은 film_expired 27.8 같은 걸 모두 통과시킴).

### 4.5 얼굴 마스크 + 입술·볼 [제안, 근거 2.1·3.4~3.6]

- 미리보기엔 피부 마스크가 없어 색만으로 보호 → 노을·모래·나무까지 보호. **ML Kit 얼굴 윤곽(이미 `FaceStore` 에 있음)으로 얼굴 타원 마스크**를 만들고 4.2 의 `m` 에 넣으면, 얼굴 밖 피부색 물건은 필터를 제대로 먹는다. 얼굴을 못 찾으면 `m = 1`(지금과 같음).
  - 만드는 법: 타원 36점 다각형을 작은 그림(긴 변 256)에 채우고 → 가우스 흐림(얼굴 폭의 5~8%) 또는 원본을 길잡이로 guided filter(He) → 키워서 사용. 팔·몸 피부는 얼굴 마스크 밖이라 필터를 먹음 — 네이티브 엔진(selfie_multiclass 몸 피부) 붙기 전 절충 [제안, 오너 확인].
- 입술: 윤곽 4개(윗입술 위·아래, 아랫입술 위·아래)로 입술 다각형 → `mLip`. 입술은 '되돌리기'가 아니라 **색상 이동만 8° 상한, 채도·밝기는 필터대로**(색조 화장 느낌은 지키되 보라·회색으로 가는 것만 막음). 앱 `mlkit_face_locator.dart:42` 가 지금 `lowerLipBottom` 하나만 받으니 윤곽 3개 추가 필요.
  - 구현은 LUT 세 번째 띠 `Glip`(입술용 상한식으로 구움) + `mix` 한 번 더: `g = mix(mix(G, Gs, m), Glip, mLip)`.
- 볼(블러셔): 색 가중치 0 이라 필터대로 감. 볼은 얼굴 마스크 안이므로 4.1 의 피부 가중치 창을 OkLCh 색상 기준으로 넓히는 게 단순함: 측정상 MST 는 OkLCh h 43.6~84.6°, 볼·입술 15~22° → 피부 창을 `h ∈ [30, 95]` 로, 그 아래(10~30°)는 입술·볼 상한식 [제안, 수치는 사진 세트로 조정]. HSV 대신 OkLCh 로 바꾸면 무채색 근처 불안정도 줄어듦.
- 세 곳: A(입술·볼 샘플 검사 추가, LUT 띠 추가), B(마스크 생성 + 셰이더), C(filter.frag 에 `uLipMask`·띠). 
- 시험: 합성 얼굴 패치(피부 MST 1~10 + 입술 2종 + 볼 1종 + 마스크 경계 그라데이션) — 입술 색상 이동 ≤ 8°(`lip_hue_shift_deg_max`), 마스크 경계 폭 안 출력 기울기 연속(인접 화소 ΔE2000 ≤ 1.5). 실제 얼굴 사진 시험은 [미확인 — 실기기·사진 세트 필요].
- 비용: 마스크는 사진·얼굴마다 1번(작은 그림), 셰이더는 텍스처 1~2장 더.

### 4.6 미리보기 섞기를 셰이더로 + 디더 [제안, 근거 2.5·3.9]

- 지금: `bakeLut` 8비트 결과를 `Paint.color` 알파로 겹침. 바꿀 것: `live_filter.frag`(또는 `live_tone.frag` 앞부분)에 `uImage`(원본), `uFull`(G 를 구운 그림), `uSkin`(Gs 를 구운 그림), `uMask` 를 넣고 4.2 식 → 결과를 톤 단계로. 슬라이더는 uniform 하나라 즉시 반영 그대로.
- 굽는 그림을 8비트가 아닌 형식으로 둘 수 있는지는 Flutter `ImageDescriptor.raw` 픽셀 형식(`rgbaFloat32` 지원 여부·속도) [미확인]. 안 되면 8비트 그대로 두되 **마지막 출력에만 디더**:

```glsl
// Gjøl: 삼각 분포 [-0.5, 1.5) LSB. 좌표 해시라 미리보기·저장이 같은 결과(결정적)
float h1 = fract(sin(dot(fragCoord, vec2(12.9898, 78.233))) * 43758.5453);
float h2 = fract(sin(dot(fragCoord, vec2(39.3468, 11.135))) * 24634.6345);
c = c + (h1 + h2 - 1.0) / 255.0;      // 마지막 8비트 변환 바로 앞에서만
```
  `applyLutRgba`(CPU)도 같은 해시로 `floor(v*255 + h1 + h2 - 0.5)`.
- 세 곳: B(Dart·셰이더 둘 다, 시험이 대조), C(엔진 출력 단계). A(verify)는 디더 영향 없음(실수로 잼).
- 시험: 합성 하늘 그라데이션(4096 px, sRGB 0.55→0.80 파랑) 에 강도 50% → 8비트 결과를 32 px 상자 평균한 값과 실수 기준값의 최대 차 ≤ 0.6 LSB, 같은 값이 연속되는 최대 길이 지표(디더 전/후 비교). Flutter 레이어·합성의 비트 수와 감마 섞기 여부(Impeller) [미확인] — 셰이더로 옮기면 이 불확실성이 사라짐.
- 비용: 픽셀당 텍스처 3~4 읽기 + 해시 2개. 1400 px 미리보기면 보급형에서도 문제 없을 것 [미확인 — 실기기].

### 4.7 장면 따라 자동 기본 강도 [제안, 근거 3.7, 오너 결정 필요]

목표: "이미 따뜻한 사진에 따뜻한 필터"를 덜 세게. **기본값만** 바꾸고 사용자가 움직인 값은 존중.

```text
// 굽기 때 필터 설명값 (lut pack 이 계산해 filters.yaml 또는 LUT 옆 json 에 기록)
dAB  = mean over gray ramp of (OkLab(G).ab - OkLab(src).ab)     // 필터의 색 방향
dC   = mean ΔC on mid-chroma samples                             // 채도 올리는 정도
dLhi = mean ΔL for L > 0.8                                       // 밝은 곳을 올리는 정도

// 사진 통계 (64×64 축소, 얼굴 마스크 밖, 0.15 < L < 0.90)
cast = mean(ab);  chroma = mean(C);  hi = p99(L)

same = max(0, dot(cast, dAB) / max(|dAB|, 1e-4))     // 사진이 이미 필터 쪽으로 기운 양
k1 = 1 - 0.5 * clamp(same / castRef, 0, 1)           // castRef ≈ 0.02 (OkLab, 사진 세트로 조정)
k2 = 1 - 0.4 * clamp((chroma - cRef) / cRef, 0, 1) * step(0, dC)
k3 = 1 - 0.4 * clamp((hi - 0.95) / 0.04, 0, 1) * step(0, dLhi)
t_auto = t_default * max(0.5, min(k1, min(k2, k3)))
```

- 넣을 곳: 계산식은 `edit_core` 순수 함수(`adaptiveIntensity(stats, descriptor, t_default)`) — RenderPlan 에 **결과 값을 저장**해야 미리보기·저장·해시가 같다(설계서 6장 원칙). 통계는 렌더러가 축소 그림에서 한 번(`_small` 재사용). 카메라 실시간은 프레임 통계를 지수 평균으로(뒤에).
- 대안: 강도를 줄이는 대신 '겹친 성분만 빼기'(필터의 색 방향 중 사진에 이미 있는 만큼을 빼고 적용) — 더 정확하지만 LUT 를 사진마다 바꿔야 해서 4.6 셰이더가 먼저 필요.
- 학습형(Image-Adaptive 3D LUT, AdaInt, 둘 다 Apache-2.0): 사진·정답 쌍 데이터와 모델 탑재가 필요 → 지금 단계엔 과함. 설명값 + 규칙으로 시작하고 데이터가 쌓이면 검토.
- 시험: 합성 장면 3종(따뜻 2800K 풍, 중립, 차가움) × 따뜻·차가운 필터 — 따뜻 사진 + 따뜻 필터의 최종 평균 b(OkLab) 증가량이 중립 사진 대비 ≤ 60% [제안]. 사용자가 막대를 만진 뒤에는 자동값이 바뀌지 않는 것(편집 코어 시험).
- 오너 결정: 기본 강도가 사진마다 달라지는 것(설계서 19장·`filters.yaml intensity` 의미 변경) → ADR.

### 4.8 검사 강화 — `verify.dart`·`quality_gates.yaml` [제안 수치, 시험으로 조정]

| 새 항목 | 재는 법 | 제안 기준 |
|---|---|---|
| 강도 여러 개 | 기본 강도 + 100% + 전면(×front_scale) + front_lut 파일 | 피부 기준은 100% 에서도 |
| 장면 샘플(`eval_set` 실제로 사용) | 합성 패치: 하늘 그라데이션, 흰 옷(L* 92~98), 잎 초록, 음식 주황, 밤(L* < 20), 역광 | 아래 항목들에 사용 |
| `ramp_slope_min/max` | 회색·하늘·피부 램프 1024단계에서 dL*out/dL*in | 0.25~4 (현재 bw_highkey·portrait_milk·food_bright 0.00 → creative 프로필은 예외) |
| `ramp_hue_jump_deg_max` | 램프 인접 단계 OkLCh 색상 차 (C > 0.03) | 3° (hsl 띠 경계의 급변 잡기) |
| `channel_crush_pct_max` | 장면 패치(색역 안의 흔한 색)에서 원본 채널 > 0.03 인데 출력 0, 원본 < 0.97 인데 1 인 비율 | 인물·데일리 1%, 그 외 5% |
| `highlight_clip_lstar` | 흰 옷 패치 출력 L* 최대 · 대비(최대−최소) 유지율 | L* ≤ 99, 대비 ≥ 70% |
| `black_lift_rgb_max` 카테고리별 | 지금 검사 그대로 | 인물·데일리 16, 필름·무드 40 |
| `lip_hue_shift_deg_max` | 입술 패치 2~3종 (4.5) | 8° |
| `strength_de2000` (보고 + 범위) | 장면 패치 평균 ΔE2000 at 기본 강도 | 인물·데일리 2~6 (지금 100% 격자 ΔE76 이 1.1~16 으로 들쭉날쭉) |
| 세 곳 일치 | 4.2 시험 | 1/255 |

- 게이트를 '자연(natural)'·'개성(creative)' 두 프로필로 나눠 filters.yaml `gates: natural|creative` 로 고르게 하면 film·digicam 의 의도한 효과를 예외 목록 없이 다룰 수 있음.
- HANDOFF 의 "skin_protect: 100 필터는 어떤 색이든 통과" 문제는 4.1(되돌리기 → 상한)로도 **안 풀렸다** (2026-12-22 측정): 상한(색상 4°·채도 10%)이 기준(5°·15%)보다 작아서 마스크가 다 걸린 얼굴 가운데 샘플은 여전히 무조건 통과. → 마스크가 반쯤 걸린 '얼굴 가장자리'(보호 × 0.5)를 재는 `skin_edge_hue_shift_deg_max`(인물·데일리·톤 8°, 나머지는 숫자만)와 강도 100% 검사, 회색 예외 위생(필요 없는 예외·상한 15)을 넣음. 가장자리에서 인물 '피치'(10.4°)·'로지'(14.3°)가 걸려 그림자 분홍(split_tone shadow_sat)을 줄임 → 7.4°.

### 4.9 섞는 공간 (선택) [제안, 근거 2.4·3.1]

- 측정상 인물·데일리 필터는 sRGB↔OkLab 섞기 차이가 대부분 ΔE76 3 이하(portrait_neutral 0.15). 강한 색 필터(film_cine 11, mood_rainy 8)는 중간 강도에서 차이가 보일 수 있음.
- 하려면: `out = fromOkLab(mix(OkLab(src), OkLab(g), t))` — 픽셀당 변환 2번(cbrt·행렬). 선형광 섞기는 빛 합성용이라 강도 섞기엔 권하지 않음(Ottosson).
- 대안(싸게): 밝기·색 따로 강도 — `L = mix(sL, gL, t·kL)`, `ab = mix(sab, gab, t)` 에서 kL 을 필터별로(0.5 면 '색만 은은하게'). kL 은 t 와 곱해지지만 t=1 일 때 값을 LUT 에 굽고 sRGB 섞기로 근사하면 런타임 0 [제안].
- 결론: 4.1~4.6 뒤에 실제 사진 비교로 결정.

### 4.10 질감 효과 — 구현할 때의 기본 식 [제안, 근거 3.10~3.12]

모두 **결정적 시드**(사진 크기·좌표 기준)로 미리보기 = 저장, 크기는 **긴 변 비율**로(미리보기 1400 과 저장 4096 이 같은 느낌, 선명도 흐림 `clarityBlurSigma` 와 같은 방식).

- 그레인 (AV1 식):
  ```text
  Y  = luma(c)                                  // 감마 값(AV1 과 같은 영역)
  f  = piecewiseLinear(Y; (0,0) (0.1,0.35) (0.45,1.0) (0.8,0.55) (1.0,0.15))   // 모양 예시, 실측으로 조정
  n  = gaussTile(uv * longEdge / (1500 / size))  // 미리 만든 잡음 텍스처, 결정적
  c' = c + amount * sigmaMax * f * n * (1 - 0.4 * skinMask)    // 같은 값을 r·g·b 에 → 색 얼룩 없음
  ```
  밝은 곳·검정에서 약하게(AV1 도 0 밝기에서 0). 피부에서 조금 덜. 비용: 텍스처 1읽기.
- 비네트: 선형광에서 곱하기, cos⁴ 모양, 얼굴 위는 덜.
  ```text
  r  = length((uv - 0.5) * vec2(aspect, 1)) / length(vec2(aspect, 1) * 0.5)   // 0 중심 ~ 1 모서리
  v  = mix(1, pow(cos(r * thetaMax), 4.0), amount)        // thetaMax ≈ 30° 에서 모서리 ~56%
  v  = mix(v, 1, 0.7 * faceMask)
  c' = toSrgb(toLinear(c) * v)
  ```
  감마 값에 곱하면 어두운 쪽이 더 탁해짐 → 선형광. 비용: ALU 만.
- 할레이션: 밝은 곳 경계에만, 빨강~주황, 작게.
  ```text
  B  = max(lumLin(c) - thr, 0)                   // thr ≈ 0.8 (선형)
  H  = blur(B, sigma = longEdge / 150)           // 저해상도에서 흐려 키움
  E  = smoothstep(0, k, |H - B|)                 // 경계 가중 (Dehancer: 경계 효과)
  c'lin = c_lin + amount * gain * H * E * vec3(1.0, 0.35, 0.08)
  ```
  비용: 축소 그림 흐림 1~2 패스.
- 바뀌는 곳: B(live 셰이더 단계 추가 — 지금 톤 단계 뒤), C(엔진). A 에는 없음(LUT 밖 효과) → filters.yaml `effects` 기본값만.
- 시험: 그레인 — 밝기 0.05/0.45/0.95 평판에서 표준편차 비율이 f 모양과 ±10%, 색 채널 간 상관 ≈ 1(색 잡음 없음). 비네트 — 모서리 밝기 비율, 얼굴 마스크 안 변화 ≤ 30%. 할레이션 — 어두운 평판엔 0, 흰 점 주변 빨강 > 초록 > 파랑.

---

## 5. "필터 티 난다"의 원인 → 대응 정리

| 원인 | 근거 | 대응 |
|---|---|---|
| 기본 강도가 셈, 필터마다 세기 들쭉날쭉 | 사용자 리뷰(저장소 조사), 측정 2.3 | 4.8 `strength_de2000` 로 정규화, 4.7 자동 강도 |
| 피부 색 틀어짐 | ADR 0004 맥락, 리뷰 | 지금 보호 유지 + 4.1 상한 |
| 얼굴만 원래 색(오려 붙인 느낌) | 측정 2.2, DXOMARK(Apple 도 전체를 약하게 같이 움직임) | 4.1 |
| 입술·볼 색 이상, 피부색 물건이 필터를 안 먹음 | 측정 2.1 | 4.5 |
| 하늘·흰 옷 날림, 검정이 회색 | 측정 2.3 | 4.4, 4.8 |
| 진한 색이 평평·색상 틀어짐 | 측정 2.3 (채널 눌림 최대 45%) | 4.3 |
| 하늘 계단 | 2.5, Gjøl | 4.6 디더 |
| 사진과 상관없이 같은 보정 | Image-Adaptive 3D LUT 동기, Lightroom Adaptive | 4.7 |
| 그레인·비네트가 붙여 넣은 티 | AV1·Dehancer·cos⁴ | 4.10 (밝기별·긴 변 비율·얼굴 덜) |

---

## 6. 세 곳에 미치는 영향 요약

| 개선 | A: recipe.dart·verify.dart | B: 앱 live (live_color / live_math / live_photo / 새 셰이더) | C: filter.frag (+미래 Rust 엔진) |
|---|---|---|---|
| 4.1 피부 상한 | protectSkin 식 → 굽기 | (4.2 와 함께면) 식 삭제, 두 번째 표만 읽음 | (4.2 와 함께면) 식 삭제 |
| 4.2 LUT 두 장 + 마스크 | 검사 순서 변경 | LutCache 두 표 | 바인딩 1개, 함수 단순화 |
| 4.3 색역 자르기 | 레시피만, 다시 굽기 | 없음 | 없음 |
| 4.4 톤 가드 | 레시피 + filters.yaml 필드 | 없음 | 없음 |
| 4.5 얼굴·입술 마스크 | 입술 샘플 검사, 띠 추가 | 마스크 생성 + 셰이더 | 입술 마스크 바인딩 |
| 4.6 셰이더 섞기·디더 | 없음 | 있음 | 출력 디더 |
| 4.7 자동 강도 | 설명값 계산(lut pack) | 통계 | (엔진 통계) + **edit_core 순수 함수** |
| 4.8 검사 | 있음 | 없음 | 없음 |
| 4.9 OkLab 섞기 | 있음 | 있음 | 있음 |
| 4.10 효과 | 없음 | 있음 | 있음 |

추천 순서: **4.3 → 4.4 → 4.8(검사 먼저) → 4.1+4.2(ADR 0004 개정) → 4.6 → 4.5 → 4.7(오너 결정) → 4.10 → 4.9**.

---

## 7. 오너가 정할 것
1. ADR 0004 "피부 보호는 LUT 에 굽지 않는다" → '피부용 LUT 를 따로 굽고 마스크로 고른다'로 바꿀지 (4.2).
2. 피부 보호를 '되돌리기'에서 '변화 상한'으로 (얼굴도 필터를 조금 먹음) (4.1).
3. 미리보기에서 얼굴 밖 몸 피부는 필터를 먹어도 되는지 (네이티브 엔진 전까지) (4.5).
4. 사진마다 기본 강도가 달라지는 자동 강도 (4.7, RenderPlan 의미).
5. 게이트를 natural / creative 두 프로필로 나눌지 (4.8).

## 8. 미확인 목록
- Apple·Adobe·메이투·스노우·B612 가 필터에서 피부를 지키는 실제 식(공개 자료 없음).
- SelfieMulticlass 얼굴 피부 범주에 입술이 들어가는지.
- Flutter(Impeller) 레이어 합성의 비트 수·감마 섞기 여부, `ImageDescriptor.raw` 의 실수 픽셀 형식 지원, Flutter 조각 셰이더의 `texelFetch` 지원.
- 8비트 미리보기에서 실제 띠가 보이는지(실기기).
- McCamy 식 분모 부호(원문).
- Kasson 1995 원문 수치, Fstoppers 기사 본문(열람 실패).
- 4.3 을 적용했을 때 채널 눌림 비율이 실제로 얼마나 주는지(다시 구워 재야 함).
- 제안 수치(Hm 4°, Cm 0.12, castRef 0.02, 게이트 값들, 그레인 곡선 점)는 전부 사진 세트로 정해야 함.
- 현재 LUT 팩 전체 크기(4.2 로 두 배가 됐을 때 앱 크기 상한 여유).

## 9. 라이선스 메모 (코드를 가져올 경우)
- OkLab 변환: public domain 또는 MIT (Ottosson) — 이미 같은 상수를 씀.
- 색역 자르기: MIT, © 2021 Björn Ottosson.
- Image-Adaptive-3DLUT: Apache-2.0 · AdaInt: Apache-2.0 (LICENSE 파일 직접 확인).
- W3C Compositing 식, AV1 그레인 식, guided filter, cos⁴, Gjøl 디더: 논문·표준의 **식**만 씀(코드 복사 없음).
