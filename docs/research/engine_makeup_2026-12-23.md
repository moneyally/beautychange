<!-- 화장(메이크업) 엔진 조사 — 2026-12-23, 조사 에이전트 보고 원문 (웹 검색·공식 문서·저장소 확인). 숫자·라이선스는 쓰기 전에 다시 확인. -->

# 사진 가상 메이크업 조사 보고 (beautychange 라이브 렌더러용)

저장소 파일은 하나도 안 건드렸어. 확인한 것: 지금은 `google_mlkit_face_detection: ^1.0.3`만 쓰고, `mlkit_face_locator.dart`는 oval·leftEye·rightEye·lowerLipBottom 네 윤곽만 읽어. 셰이더는 `live_tone.frag`·`live_warp.frag`·`live_camera.frag` 세 개고, `makeup.*` 도구 10개는 전부 `engine: mask`야.

## 1. 얼굴 점은 어디서 받을까 → MediaPipe Face Landmarker 추천 (`mediapipe_vision`)

| 후보 | 버전·라이선스 | 지원 | 판단 |
|---|---|---|---|
| ML Kit 얼굴 윤곽 (지금 쓰는 것) | 플러그인 MIT | Android·iOS | 133점: 입술 바깥 11+9, 안쪽 9+9, 눈 16, 눈썹 5×2, **볼은 1점뿐, 홍채 없음**. 렌즈·아이라인·속눈썹은 못 함 |
| `google_mlkit_face_mesh_detection` | 0.7.3, MIT | **Android만, 베타** (iOS 지원 안 함이라고 문서에 적힘) | 탈락 |
| **`mediapipe_vision`** (google/flutter-mediapipe) | 0.7.0, Apache-2.0, 5일 전 배포 | Android·iOS·데스크톱·웹, Flutter 3.44 이상 (우리 3.50.3 OK) | 478점(홍채 포함), 표정값 52개, 얼굴 기울기 행렬, 같은 패키지에 머리카락·피부 나누는 `ImageSegmenter`도 있음. 사진 모드·영상·카메라 모드 다 됨 |
| `mediapipe_face_mesh` (cornpip) | 3.6.0, BSD-3 (모델은 Apache) | Android minSdk 24, iOS 13 이상 | 478점, NV21 카메라 화면·RGBA 사진 받음. **예비안** |
| `kwon_mediapipe_landmarker` / `face_overlay` | Apache-2.0 / MIT | 0.0.3 / 0.1.0 | 너무 초기 버전이라 비추 |

추천 이유:
- 렌즈에는 홍채가 꼭 필요한데 ML Kit엔 없어.
- 볼·광대·눈두덩이 넓게 덮여야 블러셔·컨투어를 제자리에 올릴 수 있어.
- 표정값(`eyeBlink`)으로 눈 감으면 렌즈·속눈썹을 흐리게 할 수 있어.
- 얼굴 기울기 행렬로 옆얼굴을 판단할 수 있어.
- Google 공식이고 Apache 라이선스야.

부위별 점 번호는 MediaPipe 공식 `face_mesh_connections`의 FACEMESH_LIPS / LEFT_EYE / LEFT_EYEBROW / LEFT_IRIS 등에서 가져다 써:
- **입술 바깥**: 61,185,40,39,37,0,267,269,270,409,291 / 146,91,181,84,17,314,405,321,375
- **입술 안쪽**: 78,191,80,81,82,13,312,311,310,415,308 / 95,88,178,87,14,317,402,318,324
- **홍채**: 가운데 468·473, 테두리 469–472·474–477
- **볼(사과존)**: 대략 50/280, 117/346
- **눈썹·눈꺼풀**: 위 상수 그대로

**확인 필요**:
- iOS 최소 버전은 문서에 안 적혀 있어. iOS 18이면 될 가능성이 높지만 직접 빌드해 봐야 함.
- 지금 쓰는 왜곡(`face_warp.dart`)은 ML Kit 그대로 둬도 돼. 다만 기준점 하나로 합치는 게 나아.

## 2. 도구별 구현법 (Dart에서 마스크 만들고, GLSL에서 섞기)

**공통 틀**
- **마스크 그리기 (Dart)**: 점들을 곡선으로 이어 `Path`를 만들고, ¼~½ 해상도 그림에 `MaskFilter.blur`로 경계를 부드럽게 해서 그려. 흐림 정도는 얼굴 폭에 비례하게.
- **마스크 묶기**: 마스크 여러 개를 RGBA 칸 하나씩에 넣어 sampler 1~2개로 넘겨. 예) R=입술, G=블러셔/컨투어, B=아이섀도, A=눈썹.
- **색 계산 (셰이더)**: OkLab(또는 Lab)에서 함.
- **평균값**: 부위 평균 밝기 `L̄`와 편차 `σ`는 Dart가 줄인 그림에서 재서 값으로 넘겨.
- **섞기**: `out = mix(orig, made, M·amount)`

**피부톤 맞춤**
- 볼 부분 평균으로 ITA = atan2(L*−50, b*)·180/π 계산.
- ITA<10(어두운 피부)이면:
  - 밝은 색을 그냥 덮는(normal) 대신 곱하기(multiply)·소프트라이트로 섞어. 안 그러면 잿빛(ashy)이 돼.
  - 블러셔·섀도가 원래보다 밝아지지 않게 막아: `L' ≤ L + 0.02`
  - 진하기: `α·clamp(1+0.4(0.6−L̄skin)/0.6, 0.8, 1.4)`

**makeup.lip (입술)**
- **마스크**: 바깥 윤곽 채움 − 안쪽 윤곽 채움. 경계 흐림은 입 폭의 1.5~2.5%, 바깥선은 1px 안으로 줄여.
- **치아 막는 2차 검사**: 치아(L>0.75, 채도<0.04)와 입 속 어둠(L<0.15)은 마스크를 0으로.
- **색**: Lab 평균 옮기기(srivatsan-ramesh, MIT 방식)에 결을 살리는 항을 더함.
  - `L' = Lt + (L−L̄)·d` (d≈1.0~1.2, 원래 결이 남음)
  - `ab' = mix(ab, ab_t, coverage)`
- **finish 값별**:
  - matte: 밝은 부분을 눌러 `L' −= 0.6·max(0, L−(L̄+σ))`
  - glossy: 원래 반사를 키워 `spec = smoothstep(L̄+0.5σ, L̄+2σ, highpass(L))`를 흰색으로 더하고, 아랫입술 가운데(14번 근처)에 가우시안 광택 한 덩어리를 실제 밝기에 맞춰 곱해. Google AR 립스틱도 반사를 따로 만들어.
  - gradient: 안쪽 선에서 멀어질수록 옅게 `w = 1−smoothstep(0,1,d_inner/d_max)`

**makeup.blush (블러셔)**
- 볼 점에서 관자놀이 쪽으로 기운 타원 가우시안 `exp(−d²/2σ²)`. 크기는 얼굴 폭의 약 0.18×0.11.
- 얼굴 윤곽과 피부 마스크 안으로 자르고, 눈·코는 빼.
- **색**: `ab += M·amount·0.5·(ab_t − ab_skin)`, 밝기는 아주 조금만 낮춤 `L −= 0.03·M`.
- 밝기는 원래 것에 차이만 더해서 피부 결이 그대로 남아.

**makeup.contour (컨투어)**
- 어둡게(shade): 광대 아래(귀 앞 234/454 → 입꼬리 중간쯤), 턱선, 콧볼 옆. `L' = L(1 − s·M)`, 채도는 낮춰 회갈색으로.
- 밝게(highlight): 광대 위, 콧대(6·197·195), 윗입술산(0), 턱 끝. `L' += h·M·(1−L)·0.3`
- 마스크는 크게 흐려(얼굴 폭의 4~6%).

**makeup.eyeshadow (아이섀도)**
- 위 눈꺼풀 선에서 눈썹 아래 선 쪽으로, 눈꺼풀~눈썹 거리의 40%까지 옅어지게.
- 눈 바깥쪽이 더 진하게 `×(0.6+0.4t)` (t는 눈 안쪽 0 → 바깥쪽 1).
- 눈 뜬 부분(눈 윤곽을 1px 넓힌 것)은 빼.
- 섞기는 곱하기·소프트라이트로. 그래야 쌍꺼풀 주름이 살아.

**makeup.eyeliner / makeup.lashes (아이라인·속눈썹)**
- `asset` 값이니까 그림 틀 방식으로 해. GPUPixel이 쓰는 방식이야: 입 모양 그림을 점 위 삼각형 그물에 붙이고 곱하기·오버레이로 섞음.
- **Dart**: 위 눈꺼풀 점을 따라 바깥으로 두께만큼 띠를 만들고(u=선 따라가는 위치, v=두께 방향), `Canvas.drawVertices` + `ImageShader`로 라이너·속눈썹 그림을 붙여 덧그림을 만들어.
- **셰이더**: 곱하기로 섞고, 0.5px 흐림 + 진하기 0.85로 스티커처럼 떠 보이지 않게.
- 눈 깜빡임 값(`eyeBlink`)이 크면 흐리게.

**makeup.lens (렌즈)**
- 홍채: 가운데 468/473, 반지름 r = 테두리 4점까지 거리 평균.
- **마스크**: 원(r) ∩ 눈 뜬 부분. 이걸로 눈꺼풀이 홍채를 가리는 게 자동으로 돼.
- 동공(0.35~0.45r)은 색 안 넣고, 0.9~1.0r는 테두리 고리로 조금 어둡게.
- **색**:
  - `L' = mix(L, Lt + (L−L̄iris)·1.5, a)` → 홍채 결이 남아.
  - `ab' = mix(ab, ab_t, a)`
  - 반짝이는 점(L>L̄iris+2σ이고 채도 낮은 곳)은 원본 그대로 둬.
- 경계 흐림 1px.

**makeup.brow (눈썹)**
- 눈썹 위·아래 윤곽으로 다각형을 만들고, 경계 흐림은 작게.
- 털 사이 빈 곳은 옅게 채워 `L' = mix(L, min(L, Lt+(L−L̄)·0.5), a)`, 색 쪽(ab)은 원하는 색으로.
- 앞머리가 덮는 부분은 머리카락 마스크로 빼: `×(1−hair)`.

**makeup.glitter (글리터)**
- 셰이더에서 칸마다 무작위 점을 뿌려(칸 크기 = `size` 값).
- 점마다 반짝임 `pow(hash, k)`을 스크린 방식으로 더하고, **그 자리 밝기를 곱해** 그늘엔 안 반짝이게.
- 사진은 그대로 멈춰 있고, 카메라는 고개 각도에 따라 반짝임 위상을 바꿈.
- 위치(`area`)는 eyelid·under_eye·cheek·lip 중 해당 마스크를 씀.

**makeup.look (풀메이크업)**
- 위 도구들의 값을 묶은 프리셋으로 만들어. 고정 목록이 아니라 부품 + 값 조합.

## 3. 라이선스 (MIT/Apache/BSD만)

- **가져다 써도 됨**:
  - google/flutter-mediapipe — Apache-2.0
  - mediapipe_face_mesh — BSD-3
  - GPUPixel — **지금 LICENSE 파일은 Apache-2.0** (git clone 해서 직접 확인함. 예전 목록 사이트들엔 MIT로 나옴)
  - srivatsan-ramesh/Virtual-Makeup — MIT (Lab 평균 옮기기)
- **쓰지 마**:
  - zllrunning/face-parsing.PyTorch — 코드는 MIT지만 학습 데이터 CelebAMask-HQ가 비상업용이라 **학습된 모델은 상업적으로 못 씀**
  - Charan0/Virtual-Makeup — LICENSE 파일이 없어서 못 씀
- **방법만 참고 (코드 없음)**: Li 외 CVPR 2015 논문(알베도·음영·반사층으로 나눠서 화장), Banuba(상용 문서).
- **셀피 머리카락·피부 나누는 모델**: 커뮤니티 사본엔 Apache-2.0으로 적혀 있는데, 공식 모델 설명서는 못 찾았어 → 미확인, 직접 확인 필요.

## 4. 함정과 대처

- **입 벌림·웃음**: 안쪽 입술 점 + 치아·입속 색 검사로 막고, 입술 두께가 2px보다 얇으면 립 진하기를 줄여.
- **안경**: 렌즈 반사가 홍채 위에 있으면 반짝임 보존 규칙이 지켜 줘. 테가 눈썹을 덮으면 셀피 모델의 '그 밖(액세서리)' 칸으로 빼고, 홍채가 잘 안 잡히면 렌즈를 건너뛰어.
- **옆얼굴**: 기울기 행렬로 좌우 회전(yaw)을 구해서, 먼 쪽 볼·섀도는 cos(yaw)만큼 줄이고 45° 넘으면 꺼.
- **어두운 피부**: ITA 맞춤을 쓰고 normal 섞기를 금지(잿빛 방지). 입술 색이 고르지 않아도 평균 옮기기 + 결 살리기로 자연스럽게 돼.
- **어두운 조명·노이즈**: 평균·편차는 흐린 그림에서 재고, σ가 크면 결 살리기 배율 d와 광택 세기를 줄여(노이즈까지 키우지 않게).
- **실시간 카메라**: 점은 One Euro 필터로 떨림을 줄여. 블러셔·컨투어는 셰이더에서 타원 수식으로 바로 계산(빠름)하고, 다각형 마스크는 256px로 매 장면마다 Canvas에 그려.

## 출처

- https://pub.dev/packages/google_mlkit_face_mesh_detection
- https://pub.dev/packages/mediapipe_vision
- https://github.com/google/flutter-mediapipe
- https://pub.dev/packages/mediapipe_face_mesh
- https://pub.dev/packages/kwon_mediapipe_landmarker
- https://pub.dev/packages/face_overlay
- https://developers.google.com/ml-kit/vision/face-detection/face-detection-concepts
- https://ai.google.dev/mediapipe/solutions/vision/face_landmarker
- https://github.com/google-ai-edge/mediapipe/blob/master/docs/solutions/face_mesh.md
- https://research.google/blog/real-time-ar-self-expression-with-machine-learning/
- https://github.com/pixpark/gpupixel (`src/filter/face_makeup_filter.cc`·`lipstick_filter.cc`)
- https://github.com/srivatsan-ramesh/Virtual-Makeup
- https://github.com/zllrunning/face-parsing.PyTorch
- https://openaccess.thecvf.com/content_cvpr_2015/html/Li_Simulating_Makeup_Through_2015_CVPR_paper.html
- https://docs.banuba.com/face-ar-sdk-v1/effect_api/makeup
- https://huggingface.co/yolain/selfie_multiclass_256x256
