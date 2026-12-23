# 메타·인스타그램 얼굴 효과 기술 조사 (전체판)

조사일: 2026-12-23 (UTC). 모든 주장 옆에 출처 주소와 날짜를 붙였어. 확인 못 한 건 "미확인"으로 적었어.
저장소 파일은 하나도 안 바꿨어.

---

## 0. 결론 먼저

1. **메타 효과를 우리 앱에 가져다 쓸 길은 없어.** 외부 제작자용 AR 플랫폼(Spark)은 2025-01-14 문 닫았고, 효과를 다른 앱에 넣는 SDK·API도 못 찾았어.
   합법적으로 할 수 있는 건 **"인스타 스토리로 보내기"** 하나야 (공식 문서 있음).
2. **메타는 진짜 얼굴 추적 방식을 거의 공개 안 했어.** 공개된 건 조각뿐(2016 Caffe2Go, 2017 AR 플랫폼 글, 2022 사람 분리 글, 2025 ExecuTorch 글).
   반대로 **구글 MediaPipe는 같은 종류의 기술을 논문·코드로 다 공개했고 Apache-2.0**이라 그대로 쓸 수 있어. 메타 같은 느낌을 내는 현실적인 길은 이쪽이야.
3. 인스타 같은 "고급스러움"은 대부분 이 다섯 가지에서 나와: **떨림 없는 추적 / 얼굴 3D 그물(메시)에 붙이기 / 가려짐 처리 / 피부 부분만 매끈 / 빛에 맞춘 색.**
4. **주의**: 10대 대상 "뷰티 필터"는 규제가 빠르게 생기는 중이야 (틱톡 18세 미만 제한 2024-11, 미국 주 정부–메타 합의 2026-08, EU 법안 제안). 한국 법은 미확인.

---

## 1. 메타·인스타 효과 생태계 (2025~2026)

### 1-1. Spark AR 종료
- 발표 2024-08-27, 종료 **2025-01-14**. 외부 제작자·브랜드가 만든 AR 효과는 그날부터 인스타·페북·메신저에서 사용 불가. 메타가 만든 효과는 계속 제공.
  출처: Meta Spark 공식 공지 https://spark.meta.com/blog/meta-spark-announcement/ (2024-08-27)
- 이미 올라간 릴스·스토리는 그대로 남고, Spark 스튜디오·Hub 파일은 접근 불가.
  출처: Social Media Today 등 보도 https://www.socialmediatoday.com/news/metas-shutting-down-spark-ar-studio/725443/ (2024-08), TechCrunch https://techcrunch.com/2024/08/27/creators-are-angered-by-metas-spark-ar-shutdown-saying-theyll-be-out-of-work-with-little-notice (2024-08-27)
- 이유: 다른 제품(AI·안경 같은 새 기기)에 투자를 돌리기 위해. 출처: 위 공식 공지, Neowin https://www.neowin.net/news/meta-is-shutting-down-spark-ar-effects-platform/ (2024-08)
- Spark는 2017년 "Camera Effects Platform"으로 시작. 출처: https://vrarwiki.com/wiki/Spark_AR (참고용 위키)

### 1-2. 지금 인스타가 주는 효과
| 무엇 | 언제 | 방식 | 출처 |
|---|---|---|---|
| 메타가 직접 만든 카메라 AR 효과 | 계속 | 실시간 AR(기기 안) | Spark 공지 (2024-08-27) |
| 릴스 카메라 "Touch Up"(피부 매끈) | 2021-02 첫 출시, 2025-11 조절 슬라이더 | 실시간, 녹화본에 구워짐 | https://www.digitalinformationworld.com/2021/02/instagram-is-rolling-out-touch-up.html (2021-02), https://petapixel.com/2025/11/25/instagram-updates-camera-so-you-can-film-20-minute-reels (2025-11-25), https://storrito.com/resources/how-instagrams-new-20-minute-reels-camera-actually-works/ |
| Edits 앱 "Restyle"(생성형 영상 바꾸기) | 2025-06 | 생성형 AI (서버 추정) | https://petapixel.com/2025/06/12/edits-video-app-for-instagram-gets-new-restyle-generative-ai-tool (2025-06-12) |
| 스토리 "Restyle"(글로 사진·영상 바꾸기, "머리에 왕관 씌워줘") | 2025-10-23 | 생성형 AI, 메타 AI 약관 동의 필요 | 인스타 공식 https://about.instagram.com/blog/announcements/ai-restyle-instagram-stories/ , TechCrunch https://techcrunch.com/2025/10/23/instagram-users-can-now-use-meta-ai-editing-tools-directly-in-ig-stories/ (2025-10-23) |
| 스토리 AI 효과 30여 개 (Muse Image 모델: Night Flash·Disposable·Puffer·Paper Doll·IG Charms) | 2026-07 초 (07-10 업데이트), 미국만 | 생성형 이미지 | 인스타 공식 https://about.instagram.com/blog/announcements/new-ai-effects-in-instagram-stories |
| Edits "Effect Builder"(글로 효과 만들어 스토리에 공개, 24시간 안 심사) | 2026-11-10, 미국 성인만 | 생성형 이미지, AR·얼굴 추적 언급 없음 | 9to5Mac https://9to5mac.com/2026/11/10/instagram-effect-builder-lets-you-create-images-with-an-ai-prompt/ (2026-11-10), https://www.socialmediatoday.com/news/instagram-launches-visual-effects-creator-for-edits/874205/ |

→ **흐름**: 메타는 "외부 제작자 실시간 AR"을 접고 "생성형 AI 효과"로 옮겨감. 생성형은 사진을 서버로 보내야 하는 구조로 보여서(서버 처리 여부는 공식 확인 미확인) **"카메라 화면은 기기 밖으로 안 나간다"는 우리 원칙과 안 맞아.**

### 1-3. 제3자 앱이 합법적으로 쓸 수 있는 것 (예/아니오)
| 항목 | 답 | 근거 |
|---|---|---|
| 메타·인스타 효과를 우리 앱 카메라에 넣는 SDK | **아니오** (못 찾음) | Spark 종료 공지에 대체 SDK 없음. 외부 보도도 "제작자 도구였지 넣어 쓰는 SDK 아님". https://spark.meta.com/blog/meta-spark-announcement/ (2024-08-27) |
| 우리가 만든 효과를 인스타에 올려 남들이 쓰게 하기 | **아니오** (2025-01-14 이후) | 같은 공지 |
| Edits Effect Builder로 효과 올리기 | 사람 손으로는 **예**(미국 성인만), 앱 연동 API는 **못 찾음** | 9to5Mac (2026-11-10) |
| Restyle·Muse 효과를 API로 부르기 | **못 찾음**. 있어도 서버로 사진을 보내는 구조라 우리 원칙과 충돌 | 위 인스타 공식 글들 |
| 우리 앱에서 찍은 사진·영상·스티커를 **인스타 스토리로 보내기** | **예** (공식). 페이스북 App ID 필요(2023-01부터), 안드로이드 `com.instagram.share.ADD_TO_STORY` 인텐트, iOS `instagram-stories://share` + 붙여넣기판, 배경 720×1280 이상·영상 20초 이하 | 공식 문서 https://developers.facebook.com/docs/instagram-platform/sharing-to-stories/ (조회 2026-12-23) |

참고(오픈소스 아님 — 우리 규칙상 별도 판단 필요):
- Snap Camera Kit: 스냅 렌즈를 남의 앱에 넣는 공식 SDK. 렌즈는 Camera Kit로만, 일부 약관 판본은 수익화에 스냅 사전 서면 동의 필요. https://www.snap.com/terms/snap-camera-kit (판본마다 다름, 최신 영어판 재확인 필요)
- Banuba Face AR SDK: 유료, 가격 비공개, 14일 체험, 토큰 필요. https://www.banuba.com/pricing , https://github.com/Banuba/quickstart-flutter-plugin (마지막 커밋 2026-11-27)

---

## 2. 메타는 실시간 얼굴 효과를 어떻게 만드나 (공개된 것만)

### 2-1. 메타 공식 기술 글
- **2016-11-08 Caffe2Go**: 휴대폰 안에서 신경망을 실시간으로 돌리는 틀. 모델 크기를 100분의 1로, iPhone 6s에서 20FPS 영상 화풍 바꾸기 목표, 합성곱 층 손보기·초반에 이미지 줄이기·NEON 가속.
  https://engineering.fb.com/2016/11/08/android/delivering-real-time-ai-in-the-palm-of-your-hand/ , Engadget https://www.engadget.com/2016-11-08-facebook-caffe2go-mobile-ai.html
- **2016-03-09 MSQRD(Masquerade) 인수**: 얼굴 추적 + 3D 효과·얼굴 바꾸기 앱. 금액 비공개, 창업자들 런던 사무실로.
  https://thenextweb.com/news/facebook-just-acquired-face-swap-app (2016-03-09), https://siliconangle.com/2016/03/09/facebook-has-acquired-selfie-face-swap-and-filter-app-maker-masquerade/
- **2017-12-12 AR 플랫폼 글**: 얼굴 추적기는 "모양을 아는 물체" 전용 추적기, **저사양 폰에서도 돌게 최적화**, 고사양 폰은 여러 추적 알고리즘을 다 돌려 최고 품질, 메모리 부족하면 추적기를 끔, 흔들림(모션 블러)이 심하면 자이로 등 관성 센서 추적으로 바꿈.
  https://research.facebook.com/blog/2017/12/building-facebooks-platform-for-large-scale-ar-experiences/
- **2018-01-25 Mask R-CNN2Go**: 몸 자세·사람 분리를 폰에서 실시간, 모델 몇 MB.
  https://research.facebook.com/blog/2018/1/enabling-full-body-ar-with-mask-r-cnn2go/
- **2022-02-08 사람 분리(배경 흐림·가상 배경·AR 효과, 인스타 포함)** — 메타가 공개한 것 중 제일 자세함:
  - 구조: FBNetV3 백본, 무거운 인코더 + 가벼운 디코더.
  - **떨림 줄이기**: 입력에 4번째 칸으로 "이전 프레임 결과 마스크"를 넣음(첫 프레임은 빈 칸).
  - 테두리: 정답·예측 양쪽 테두리를 보는 boundary cross-entropy 손실, 0 대신 가장자리 복제 패딩.
  - 평가: IoU 90% 넘으면 배포 기준, 그 위로는 테두리 IoU·**프레임 간 일관성**(광학 흐름으로 다음 프레임에 옮겨 비교)으로 봄. 피부색·성별 차이 점검(1,100개 영상).
  - "IoU 점수만큼 테두리 안정성이 중요" — 잘못 자르면 방 안이 노출되니까.
  - PyTorch로 학습, Spark AR로 배포, 기기 안 추론. 1.5년 걸림.
  https://ai.meta.com/blog/creating-better-virtual-backdrops-for-video-calling-remote-presence-and-ar/
- **2022-12-02**: 인스타·페북·메신저·Spark의 **기기 안 AI 전부가 PyTorch Mobile**, 셀카 AR 효과는 지연·통신 때문에 서버로 못 함.
  https://ai.meta.com/blog/pytorch-ai-smartphones-computers/
- **2025-07-28 ExecuTorch**: 인스타 "Cutouts"(사진→움직이는 스티커)를 SqueezeSAM(경량 SAM)으로 기기 안에서. 개인정보는 기기에 남김을 이유로 듦.
  https://engineering.fb.com/2025/07/28/android/executorch-on-device-ml-meta-family-of-apps/
  SqueezeSAM 논문(메타 저자, 원래 SAM보다 62.5배 빠르고 31.6배 작음): https://arxiv.org/abs/2312.06736 (2023-12-11, v3 2024-05). 모델 가중치 공개 라이선스는 미확인.
- Spark AR은 머리카락·피부·사람 분리 마스크를 한 효과 안에서 섞는 기능을 제공했음 (위 검색 결과의 Spark 블로그 요약, 원문 페이지는 지금 종료 공지로 바뀌어 직접 확인 못 함 → 일부 미확인).
- Spark AR의 보정(Retouching) 재질 속성: `skinSmoothingFactor`(피부 매끈), `eyeBrighteningFactor`(눈 밝게), `teethWhiteningFactor`(치아 미백), `fullScreen`. 커뮤니티 문서 https://sparkar-community.gitbook.io/docs/materialsmodule/retouchingmaterial
  → 메타 효과도 결국 "피부 매끈 + 눈 밝게 + 치아 하얗게" 같은 단순한 부품 조합이었다는 뜻.
- 한 효과에서 최대 5명 얼굴 추적(얼굴마다 Face Tracker 하나). 3자 튜토리얼 https://lab.arts.ac.uk/books/spark-ar/page/how-to-get-started-with-face-tracking-in-spark-ar (공식 문서는 사라짐 → 2차 출처)

**메타의 실제 얼굴 메시·추적 모델 논문은 못 찾았어** (여러 번 검색). F8·SIGGRAPH·CVPR에서 메타 제품용 얼굴 추적기를 공개한 글은 확인 못 함.

### 2-2. 같은 종류를 공개한 구글 MediaPipe (우리가 실제로 따라 할 수 있는 쪽)
- **얼굴 3D 메시 논문** (Kartynnik 외, 2019-07): 468점 3D 메시, 휴대폰 GPU에서 100~1000+ FPS, 앞 프레임 결과로 얼굴 영역을 잘라 매번 검출기를 안 돌림.
  **떨림 줄이기 = 점마다 1€ 필터, 속도 추정 창을 얼굴 크기로 맞춤** ("가만있을 땐 떨림 제거, 빨리 움직일 땐 지연 제거").
  https://arxiv.org/abs/1907.06724 (논문 5장 원문 확인)
- **구글 AI 블로그 2019-03-08**: 메시로 할 수 있는 렌더링 — 얼굴 뒤에 있는 안경다리를 가리기(가려짐), 안경에 환경 반사, **가상 물체가 얼굴 메시에 그림자를 드리움**, 입술에 정반사(반짝), 페이스 페인팅은 **밝기를 따라가는 재질**.
  https://research.google/blog/real-time-ar-self-expression-with-machine-learning/
- **머리카락 분리·재염색 논문**(2019-07): 이전 마스크를 4번째 입력 칸으로 → IoU는 0.5%만 오르지만 **눈으로 보는 품질은 크게 좋아짐**, 512×512에서 IoU 81%.
  https://arxiv.org/abs/1907.06740 , 구글 블로그 2018-03-01 https://research.google/blog/mobile-real-time-video-segmentation/
  → 메타 2022 글과 **똑같은 아이디어**. 업계 표준 기법이라는 뜻.
- **MediaPipe 소스 코드에서 확인한 것** (github.com/google-ai-edge/mediapipe, Apache-2.0, 마지막 커밋 2026-12-22, 별 38.3k):
  - `mediapipe/graphs/face_effect/` : 안경·페이스페인트 실시간 효과 예제. 점 떨림 줄이기 설정 `velocity_filter { window_size: 5, velocity_scale: 20 }`.
  - `mediapipe/modules/face_geometry/` : 표준 얼굴 모델(`canonical_face_model.obj`·UV 그림 포함) + 얼굴 3D 자세 계산 + 효과 렌더러.
  - 렌더러 `effect_renderer.cc` 의 **가려짐 방식**: 얼굴 메시를 "색은 안 쓰고 깊이만 쓰는" 모드(`glBlendFunc(GL_ZERO, GL_ONE)` + 깊이 테스트)로 먼저 그림 → 그 뒤 안경을 그리면 얼굴 뒤쪽은 자동으로 안 보임.
  - `segmentation_smoothing_calculator.cc` : 마스크 깜빡임 줄이기. 값이 0.5 근처(애매)일수록 이전 마스크를 더 섞음: `new + (prev - new) * (uncertainty * ratio)`, 예시 ratio 0.9. GPU 셰이더판도 있음.

### 2-3. 정리: 인스타 효과가 "좋아 보이는" 이유 → 우리가 따라 할 기법
| 비결 | 근거 | 우리 방식 |
|---|---|---|
| 떨림 없음 | MediaPipe 논문 1€ 필터, 메타 2017 관성 대체 | 점마다 1€ 필터(얼굴 크기 보정) |
| 얼굴 표면에 딱 붙음 | 468/478점 메시 + 표준 UV | 스티커·주근깨·볼터치를 메시 삼각형에 붙임 |
| 앞뒤 가려짐 | 구글 블로그, MediaPipe 렌더러 | 얼굴 메시로 깊이 가리기, 머리카락 마스크로 귀·왕관 뒤로 |
| 테두리 안 깜빡임 | 메타 2022, 구글 2018 | 이전 마스크 섞기 셰이더 |
| 피부만 매끈 | Spark Retouching, 인스타 Touch Up | 피부 마스크 안에서만 엣지 보존 흐림 |
| 빛에 맞음 | 구글 블로그(그림자·밝기 재질·입술 반짝) | 얼굴 밝기·색온도를 재서 스티커 색 맞추기, 접촉 그림자 |
| 저사양에서도 돔 | 메타 2017(기기 등급별 추적기) | 기기 등급별로 모델·해상도 낮추기 |

---

## 3. 깃허브: 쓸 수 있는 것 / 못 쓰는 것

### 3-1. 메타(facebookresearch 등) — 날짜는 `git clone --depth 1`로 직접 본 마지막 커밋
| 저장소 | 라이선스 | 마지막 커밋 | 쓸 만함? |
|---|---|---|---|
| facebookresearch/segment-anything (SAM) | **Apache-2.0** | 2024-09-18 | 상업 OK. 실시간 카메라엔 무거움 (사진 편집용) |
| facebookresearch/sam2 | **Apache-2.0** | 2024-12-15 | 상업 OK. 무거움 |
| yformer/EfficientSAM (메타 저자) | **Apache-2.0** | 2024-12-24 | 상업 OK. 사진 "누끼" 기능엔 후보 |
| facebookresearch/detectron2 | **Apache-2.0** | 2026-12-17 | 서버 학습용. 앱에 직접 X |
| facebookresearch/pytorch3d | **BSD** | 2026-12-23 | 3D 학습 도구. 앱에 직접 X |
| pytorch/executorch (메타 앱의 실제 기기 AI 엔진) | **BSD** | 2026-12-23 | 상업 OK. 우리가 직접 모델 학습할 때만 의미 |
| facebookresearch/sapiens (사람 몸·얼굴 분석) | **CC-BY-NC 4.0 = 상업 금지** | 2026-05-26 | **못 씀** |
| SqueezeSAM | 가중치 공개 라이선스 미확인 | — | 미확인이라 보류 |

→ **메타 오픈소스 중에 "실시간 얼굴 메시·뷰티"를 바로 주는 건 없어.** 쓸 만한 건 SAM 계열(사진 편집용 누끼) 정도.

### 3-2. 그 밖의 좋은 오픈소스
| 프로젝트 | 라이선스 | 별 | 마지막 커밋 | 플랫폼 | 메모 |
|---|---|---|---|---|---|
| google-ai-edge/mediapipe | **Apache-2.0** | 38.3k | 2026-12-22 | 안드·iOS·웹 등 | 얼굴 478점·표정 52개·머리 자세 4×4 행렬, 머리카락·피부 분리, 효과 렌더러 예제 |
| google/flutter-mediapipe (`mediapipe_vision` 0.7.0, pub 게시자 google.dev) | **Apache-2.0** | 309 | 2026-12-16 (pub 0.7.0 = 2026-12-17) | 안드·iOS·웹·데스크톱 | 플러터 공식. **2026-11-05 첫 판 → 1.0 전, 6주 새 12판** = 바뀔 위험. 얼굴 추적: iOS Metal·안드 GPU. **사람 분리: 안드는 CPU만**. 안드 YUV 카메라 프레임은 RGBA로 바꿔 넣어야 함 |
| pixpark/gpupixel | **Apache-2.0** | 2.6k | 2026-09-26 | 안드·iOS·맥·윈·리눅스 (C++/OpenGL ES) | 피부 매끈·미백·얼굴 갸름·립스틱·볼터치. **단, 얼굴점 찾는 `mars-face-kit`은 소스 없는 바이너리(.so/.a)에 라이선스 파일 없음 → 그 부분은 쓰지 말고 셰이더만 참고** |
| jeeliz/jeelizFaceFilter | **Apache-2.0** | 3.0k | 2025-11-14 | 웹(WebGL)만 | 플러터 모바일엔 직접 X |
| bdero/flutter_scene | **MIT** | — | 2026-12-22 (pub 0.25.1 = 2026-12-19) | Flutter GPU 위 | glTF 3D(PBR·그림자). **Flutter GPU가 아직 "초기 미리보기·API 안정성 보장 없음"** → 위험 |
| casiez/OneEuroFilter (1€ 필터 원저자) | **BSD**(파이썬·C++·자바·JS·TS), MIT(C) | — | 2026-11-18 | 어디든 | 떨림 줄이기 표준 |
| BradLarson/GPUImage | **BSD** | — | 2016-05-26 | iOS | LUT 색 필터 방식(`GPUImageLookupFilter`)의 원조. 오래됨 → 방식만 참고 |
| MediaPipe 모델: FaceLandmarker(3.76MB), SelfieMulticlass(배경·머리카락·몸피부·얼굴피부·옷·기타, 256×256), HairSegmenter(512×512) | **Apache-2.0** (모델카드) | — | 모델 2023 | — | 멀티클래스 mIoU 77%, 가장 어두운 피부색 구간 68%로 낮음 https://huggingface.co/litert-community/MediaPipe-ImageSegmenter-Selfie-Multiclass , https://huggingface.co/litert-community/MediaPipe-FaceLandmarker |

참고 — 구글 ML Kit **얼굴 메시**(468점)는 **안드로이드 전용·베타**(SLA 없음, 최대 2명, 2m 안) → iOS까지 해야 하는 우리에겐 부적합. https://developers.google.com/ml-kit/vision/face-mesh-detection (조회 2026-12-23)

플러터 쪽 제약 (공식 문서 2026-12-08, 플러터 3.50 기준):
- 조각 셰이더만(정점 셰이더 X), `sampler2D`만, UBO 없음, 다른 타일 모드 X. https://docs.flutter.dev/ui/design/graphics/fragment-shaders
- `ImageFilter.shader`로 **위젯(카메라 미리보기 포함)에 셰이더를 바로 씌울 수 있음 — 임펠러에서만**. 첫 sampler2D에 입력이 들어감, 추가 샘플러 묶는 건 문서에 안 나옴(시험 필요). https://api.flutter.dev/flutter/dart-ui/ImageFilter/ImageFilter.shader.html
- `Canvas.drawVertices` + `Vertices(textureCoordinates:)` + `ImageShader` = **삼각형 그물에 그림 입히기** (2D 얼굴 메시에 볼터치·주근깨 텍스처 입히는 데 딱). https://api.flutter.dev/flutter/dart-ui/Canvas/drawVertices.html , https://api.flutter.dev/flutter/dart-ui/Vertices/Vertices.html
- Flutter GPU(3D용 저수준)는 엔진 문서상 "early preview, API 안정성 보장 없음". https://flutter.googlesource.com/mirrors/flutter/+show/HEAD/docs/engine/impeller/Flutter-GPU.md

---

## 4. 추천: 인스타 느낌 내는 업그레이드 순위

(노력은 개발자 1명 기준 대략. 위험 = 안 되거나 다시 해야 할 가능성)

### ① 얼굴 추적 바꾸기: ML Kit 윤곽선 → MediaPipe 얼굴 478점 + 표정 52개 + 머리 자세
- 왜: 윤곽선 점은 듬성듬성해서 볼·이마·콧등 표면에 붙이기 어렵고 3D 기울기가 없음. 478점 3D + 4×4 자세 행렬이면 귀·안경·왕관을 고개 돌림에 맞춰 원근 처리, 표정(눈 감기·입 벌림)에 맞춰 효과 반응.
- 어떻게: `mediapipe_vision` `FaceLandmarker(runningMode: liveStream, outputFaceBlendshapes: true)`. iOS는 카메라를 BGRA로 받아 바로, 안드는 YUV→RGBA 변환 필요(네이티브에서). 늦으면 프레임을 버리는 구조라 밀리지 않음.
- 라이선스: Apache-2.0 (코드·모델)
- 노력: 1~2주
- 위험: 중간. 패키지가 1.0 전(2026-11 첫 판) → 버전 고정 + ML Kit를 비상용으로 남겨 둘 것. 안드 변환 비용.
- 출처: https://developers.google.com/edge/mediapipe/solutions/vision/face_landmarker , https://pub.dev/packages/mediapipe_vision

### ② 떨림 없애기: 1€ 필터 + 얼굴 크기 보정 (+ 그리기 사이 보간)
- 왜: 인스타 효과가 "고급"으로 보이는 1순위. 점이 미세하게 떨면 싸 보임.
- 어떻게: 점(x,y,z)마다 1€ 필터. 속도 기준을 얼굴 크기(두 눈 사이 거리)로 나눠서 멀리 있어도 같은 느낌. 튜닝: beta=0, mincutoff≈1Hz에서 시작 → 가만히 있을 때 떨리면 mincutoff 내리고, 빨리 움직일 때 늦으면 beta 올림. 자세 행렬(회전)도 따로 부드럽게. AI가 30fps면 화면 60fps 사이는 보간.
- 라이선스: 원저자 코드 BSD (다트로 옮겨 적기만 하면 됨, 수십 줄)
- 노력: 2~3일 · 위험: 낮음
- 출처: 논문 https://arxiv.org/abs/1907.06724 5장, 튜닝법 https://gery.casiez.net/1euro , MediaPipe 설정 `velocity_filter window 5 / scale 20`

### ③ 효과를 얼굴 표면에 "붙이기": 메시 삼각형 + 표준 UV + 섞기 모드
- 왜: 주근깨·볼터치·반짝이·눈물이 얼굴 위에 "떠 있는" 대신 피부에 "그려진" 느낌.
- 어떻게: MediaPipe 표준 얼굴 모델 UV(`canonical_face_model.obj`)에 맞춰 그린 텍스처(볼터치·주근깨·페이스페인트) 하나를 `Canvas.drawVertices`로 478점 그물에 입힘. 섞기: 볼터치·주근깨 = 곱하기(multiply)/소프트라이트, 반짝이 = 스크린/더하기. 스티커(눈물·하트)는 삼각형 무게중심 좌표로 고정 → 표정 따라 같이 움직임. 표정값으로 반응(눈 감으면 눈 밑 반짝이 숨김, 입 벌리면 효과 발동).
- 라이선스: MediaPipe 모델·UV Apache-2.0, 플러터 기본 API
- 노력: 1~2주 · 위험: 낮음~중간
- 출처: MediaPipe `face_geometry`·`face_effect` 예제(facepaint), 구글 블로그 2019-03-08

### ④ 피부만 매끈하게 (인스타 Touch Up처럼 슬라이더)
- 왜: 셀카 앱 만족도의 핵심. 단, 눈·눈썹·입술·머리카락까지 흐리면 "필터 티"가 남.
- 어떻게: 엣지 보존 흐림(가이드 필터 = 평균·분산으로 피부결은 살리고 잡티만) — GPUPixel `beauty_face_unit_filter` 셰이더가 정확히 이 방식(평균·분산 텍스처로 섞는 비율 kMin 계산). 적용 범위 = 얼굴 피부 마스크(MediaPipe 멀티클래스 "face-skin" 또는 메시 얼굴 윤곽 − 눈·눈썹·입술). 결 살리기 위해 고주파를 조금 되돌림. 카메라 미리보기에 `ImageFilter.shader`(임펠러)로 씌우면 CPU 복사 없이 GPU에서.
- 라이선스: GPUPixel 셰이더 Apache-2.0(출처 표기), 가이드 필터는 논문 기법
- 노력: 1~2주 · 위험: 중간 (ImageFilter.shader에 마스크용 두 번째 샘플러를 묶는 게 문서에 없음 → 먼저 시험, 안 되면 마스크를 알파로 합친 이미지 경로)
- **규제 위험**: 18세 미만 피부 매끈·눈 키우기·입술 키우기는 틱톡이 이미 막음(2024-11), 미국 주 정부–메타 합의(2026-08)는 "성형 시술 같은 필터"를 미성년자에 제한, EU 집행위 대변인 "미성년자에겐 뷰티 필터 자체 금지"(KIDS Act 제안, 확정 아님). → 나이별 켜기/끄기·강도 상한을 미리 설계해 둘 것. 한국 규정은 미확인.
- 출처: 가이드 필터 https://people.csail.mit.edu/kaiming/eccv10/ , GPUPixel https://github.com/pixpark/gpupixel , 규제 https://petapixel.com/2024/12/02/tiktok-will-ban-teenagers-from-using-beauty-filters , https://www.kuow.org/npr-news/2026-10-25/when-a-teen-posts-a-selfie-how-much-filter-is-too-much-filter (2026-10-25)

### ⑤ 가려짐 + 고개 돌림 원근 (귀·안경·왕관이 "진짜 머리에 쓴" 느낌)
- 왜: 고개를 돌리면 안경다리가 얼굴 뒤로 숨고, 머리카락이 왕관·귀 앞으로 와야 진짜 같음.
- 어떻게(2단계):
  - 쉬운 판: 액세서리를 "앞 조각/뒤 조각" 두 장으로 나눠 그림(뒤 조각은 얼굴 레이어 밑). 자세 행렬의 좌우 회전(yaw)으로 원근 늘리기·숨기기. 머리카락 마스크(멀티클래스 256 "hair")로 왕관·귀 아래쪽을 잘라 머리카락 뒤에 있는 것처럼.
  - 진짜 3D 판: `flutter_scene`(MIT)로 glTF 안경·왕관을 그리고, 얼굴 메시를 "깊이만 쓰는 가림막"으로 먼저 그림(MediaPipe 렌더러 OCCLUSION 모드와 같은 원리).
- 라이선스: MediaPipe Apache-2.0, flutter_scene MIT
- 노력: 쉬운 판 1주 / 3D 판 3~4주
- 위험: 쉬운 판 낮음. 3D 판 높음(Flutter GPU 미리보기 단계). 사람 분리는 **안드에서 CPU만** → 저사양 폰은 몇 프레임에 한 번만 돌리고 이전 마스크 재사용.
- 출처: 구글 블로그 2019-03-08, MediaPipe `effect_renderer.cc`, Flutter GPU 문서

### ⑥ 마스크 깜빡임 막기 (테두리 안정)
- 왜: 메타가 2022 글에서 "IoU 점수만큼 테두리 안정성이 중요"하다고 함. 머리카락·피부 경계가 지글거리면 바로 티 남.
- 어떻게: 이전 마스크와 섞는 조각 셰이더 한 개 — 애매한 값(0.5 근처)일수록 이전 값을 더 씀. MediaPipe 공식 식 그대로 옮기면 됨(비율 0.7~0.9부터 시험).
- 라이선스: Apache-2.0 · 노력: 1~2일 · 위험: 낮음
- 출처: MediaPipe `segmentation_smoothing_calculator.cc`, 메타 https://ai.meta.com/blog/creating-better-virtual-backdrops-for-video-calling-remote-presence-and-ar/

### ⑦ 빛에 맞춘 색 (스티커가 "합성"처럼 안 보이게)
- 왜: 어두운 방에서 쨍한 스티커가 떠 있으면 가짜 티.
- 어떻게: 매 프레임 얼굴 피부 영역 평균 밝기·색온도를 재서(작은 해상도로) 스티커·메이크업 색을 그만큼 곱함. 액세서리 밑에 부드러운 접촉 그림자(구글 블로그의 "물체가 얼굴에 그림자"), 입술 글로스는 밝은 점(정반사) 한 개 더. 페이스 페인트는 밑 피부 밝기를 따라가게.
- 라이선스: 직접 구현 · 노력: 3~5일 · 위험: 낮음
- 출처: 구글 블로그 2019-03-08 (luminance-aware material, 입술 specular, 그림자)

### ⑧ 색감 필터(LUT) — 인스타 "필터" 하면 떠오르는 그 색감
- 어떻게: 512×512 LUT 그림 한 장을 조각 셰이더로 적용(GPUImage `LookupFilter` 방식). LUT는 우리가 직접 만들기(남이 만든 LUT 그림은 저작권 따로 확인).
- 라이선스: 방식만 참고(GPUImage BSD) · 노력: 2~3일 · 위험: 낮음

### 덤: 인스타 스토리로 바로 보내기 버튼
- 공식으로 허용된 유일한 인스타 연동. 우리 효과로 찍은 사진을 스토리 편집기로 바로. 페이스북 App ID 필요.
- 노력: 1~2일 · 위험: 낮음 · 출처: https://developers.facebook.com/docs/instagram-platform/sharing-to-stories/

---

## 5. 하지 말 것 / 보류
- **Sapiens(메타)**: CC-BY-NC = 상업 금지.
- **GPUPixel의 mars-face-kit**: 소스·라이선스 없는 바이너리 → 쓰지 말 것 (GPUPixel 셰이더는 OK).
- **Restyle 같은 생성형 효과**: 메타는 서버 생성형으로 가는 중이지만 우리 원칙(화면은 기기 밖으로 X)과 충돌.
- **Banuba·Snap Camera Kit**: 오픈소스가 아님(유료·약관). 쓰려면 오너가 따로 결정.
- **ML Kit 얼굴 메시**: 안드 전용·베타.

## 6. 확인 못 한 것
- 메타 제품용 얼굴 메시·추적기 논문(없거나 비공개로 보임).
- Restyle·Muse 효과가 서버에서 처리되는지 공식 문구.
- SqueezeSAM 가중치 공개·라이선스.
- `ImageFilter.shader` 에 두 번째 샘플러(마스크) 묶기 — 실제 시험 필요.
- 한국의 미성년자 뷰티 필터 규정.
- GPUPixel·MediaPipe 실제 FPS는 우리 대상 폰에서 직접 재야 함.
