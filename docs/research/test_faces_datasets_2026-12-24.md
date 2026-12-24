# 얼굴 AR 효과(안경·반짝이·귀·볼터치)·뷰티 보정 시험용 이미지 조사

조사일: 2026-12-24. 라이선스는 각 원본 페이지·LICENSE 파일을 직접 읽고 확인했어. 추측한 부분은 "미확인"으로 적었어.
오너 규칙: **가상 인물(합성·AI 생성) 성인만, 실제 인물 사진 금지, 상업 사용 가능 라이선스만**
(MIT·Apache·BSD·CC0·CC-BY OK / CC-BY-NC·연구 전용·비상업 R-UDA 금지).

---

## 1. 한눈에 보는 표

| 이름 | 라이선스 (원문 확인) | 상업 OK? | 저장소에 넣어도 됨? | 실제 인물? | 다루는 상황 | 크기 | 받는 곳 |
|---|---|---|---|---|---|---|---|
| **Microsoft FaceSynthetics** | C-UDA 계열 R-UDA: "solely for Computational Use for **non-commercial research**", "may not use the Data or any Results in any commercial offering" | ❌ | 조건부(연구용 동일 조건 강제) → 우리는 ❌ | 아니오(3D 렌더) | 70점 랜드마크·분할 정답, 자세·조명·머리카락·안경·화장 다양 | 10만 장 512px, 32GB (샘플 100장 34MB) | github.com/microsoft/FaceSynthetics |
| **Microsoft DigiFace-1M** | 같은 R-UDA (비상업 연구) | ❌ | ❌ | 아니오(3D 렌더) | 신원 1만·10만, 자세·액세서리 | 약 120만 장 | github.com/microsoft/DigiFace1M |
| **Microsoft SynthHuman (DAViD, ICCV 2025)** | **CDLA-Permissive-2.0** (데이터), 스크립트·모델 MIT. "No Restrictions on Results" | ✅ | ✅ (공유 시 CDLA 문서 같이 넣으면 됨, §2.1) | 아니오(절차적 3D 렌더) | 얼굴 카메라 약 10만 장 + 상반신·전신. 정답: 마스크·깊이·법선. **랜드마크 없음** | 약 30만 장, 330GB (5천 장씩 zip, 하나 최대 8.75GB) | github.com/microsoft/DAViD (`download_data.py`) |
| **SFHQ part 1~4** (Synthetic Faces High Quality) | GitHub MIT, Kaggle "CC0: Public Domain" (1·3·4부 확인, 2부 표시 없음) | △ 라벨은 OK, **출처 사슬 회색** | △ 라벨상 가능, 권장 X | 아니오지만 FFHQ(실사진) 학습 StyleGAN2로 만듦 | 1024px, **랜드마크(확장)·얼굴 분할 맵 포함**, 인종·나이·표정 다양 | 약 42.5만 장, 부당 14~25GB | kaggle.com/datasets/selfishgene/synthetic-faces-high-quality-sfhq-part-1 (~4) |
| **SFHQ-T2I** (같은 저자, 2024) | Kaggle·GitHub **MIT** | ✅ (단, 모델별로 거르는 걸 권장) | ✅ (MIT 고지 같이) | 아니오(글→그림 모델) | 1024px 12.3만 장, 프롬프트로 인종·자세·액세서리·머리·표정·배경 다양. CSV에 모델·프롬프트·시드. **랜드마크 없음** | 약 24.5GB | kaggle.com/datasets/selfishgene/sfhq-t2i-synthetic-faces-from-text-2-image-models |
| **Syn-Vis-v0** (Hugging Face) | 이미지 **CC0 1.0**, 묶음·메타데이터 CC-BY-SA-4.0 | ✅ | ✅ (이미지만 쓰면 출처 표시도 불필요) | 아니오(Qwen-Image 생성) | 480장 2048px + 1024px 헤드샷. **여성·30세 전후만**, 인종 다양. 랜드마크 없음 | 2.71GB | huggingface.co/datasets/retowyss/Syn-Vis-v0 |
| **Generated.photos** | 무료 = "personal, non-commercial usage only" + 링크 표시. 데이터셋 = 비공개·내부용, "may not redistribute", "online in a downloadable format" 금지. 유료(API $1/장 등)만 상업·AI 평가 권리 | 무료 ❌ / 유료 ✅ | ❌ (재배포 금지) | 아니오(GAN, 단 실제 모델 촬영으로 학습) | 다양 | — | generated.photos (약관: intercom.help/generated-photos …7872726) |
| **this-person-does-not-exist.com** | 무료 = "Only personal use"(워터마크), 유료 $14.95 = "Exclusive use". 원조 thispersondoesnotexist.com은 약관 자체를 못 찾음 | ❌ (무료) | ❌ | 아니오(StyleGAN, NVIDIA 비상업 코드·FFHQ 학습) | — | — | this-person-does-not-exist.com/en |
| **NVIDIA FFHQ** | 이미지: Flickr 실사진(일부 CC BY-NC), 데이터셋: **CC BY-NC-SA 4.0** | ❌ | ❌ | **예 (실제 사람)** | — | 7만 장 | github.com/NVlabs/ffhq-dataset |
| **GANDiffFace** | 코드 "academic purposes only"(서명 필요), 데이터 라이선스 표시 없음 | ❌ | ❌ | 아니오 | 신원 1만 | — | github.com/PietroMelzi/GANDiffFace |
| **SynFace** | 저장소에 LICENSE 없음(= 권리 부여 없음), DiscoFaceGAN 기반(실사진 수백만 장 학습) | ❌ | ❌ | 아니오 | — | — | github.com/haibo-qiu/SynFace |
| **MediaPipe 예제 이미지** (`business-person.png`) | 노트북 코드는 Apache 2.0이지만 **그림은 Unsplash 사진**(unsplash.com/photos/mt2fyrdXxzk) | — | — | **예 (실제 사람)** | 정면 1장 | — | storage.googleapis.com/mediapipe-assets/business-person.png |
| **Unsplash / Pexels 인물 사진** | 상업 OK. Unsplash: "compile images … to replicate a similar or competing service" 금지. Pexels: 다른 사진 사이트 재배포 금지, 인물을 나쁘게 쓰기 금지 | (상업은 OK) | 애매 | **대부분 실제 사람** | — | — | unsplash.com/license · pexels.com/license |
| **Google Monk Skin Tone(MST) 척도** | 10색 척도 자체 = **CC BY 4.0** (skintone.google "Get started" 원문 확인) | ✅ | ✅ (출처 표시) | 색 견본뿐 | 피부색 10단계 기준값 → 프롬프트·검사 기준으로 사용 | 10색 | skintone.google/get-started |
| **MST-E 데이터셋** (같은 곳) | 페이지에 CC BY 링크가 있지만 "should be used only as educational content, not used as a training dataset", 사진은 TONL 실제 인물 | ❌ | ❌ | **예 (실제 사람)** | 조명 다양 | — | skintone.google/mste-dataset |

### 직접 만들 때 쓸 모델(가중치) 라이선스

| 모델 | 가중치 라이선스 (원문) | 상업 | 메모 |
|---|---|---|---|
| **FLUX.1-schnell** | Apache 2.0 — "can be used for personal, scientific, and commercial purposes" | ✅ | 4단계 빠름, 영어 프롬프트 |
| **FLUX.2 [klein] 4B** | Apache 2.0 — "Open weights available for commercial use" | ✅ | **글→그림 + 여러 참조 그림 편집 한 모델**, VRAM 약 13GB (RTX 3090/4070↑). ⚠️ 9B·FLUX.2-dev 는 비상업 |
| **Qwen-Image** | Apache 2.0 | ✅ | Syn-Vis-v0 가 이걸로 만듦 |
| **Qwen-Image-Edit-2509** | Apache 2.0, "Better preservation of facial identity … pose transformations" | ✅ | 같은 얼굴 유지한 채 안경·손 가림·조명 바꾸기용 (연속 편집 유지는 직접 확인 필요) |
| **Z-Image-Turbo** (Tongyi-MAI) | Apache 2.0, 16GB VRAM, 8단계 | ✅ | 동양인 얼굴 품질이 좋다는 평이 있음(미확인) |
| SDXL base 1.0 / SD 1.5 / SD 2.1 | CreativeML OpenRAIL++-M / OpenRAIL-M. 상업 OK + "Licensor claims no rights in the Output", 단 사용 제한 조항(Attachment A)을 다음 사용자에게 넘겨야 함 | △ | 오너 허용 목록(MIT/Apache/BSD/CC0/CC-BY) **밖** → 안 쓰는 게 깔끔 |
| SDXL Turbo | "sai-nc-community" (비상업 커뮤니티), 상업은 stability.ai/license 별도 | ❌ | 쓰지 말 것 |
| FLUX.1-dev | 비상업 라이선스. 출력물은 v1.x 기준 상업 가능하다는 문구가 있으나 2025-11 v2.0 개정 논란 | ❌ | 가중치 비상업이라 제외 |
| StyleGAN2/3 (NVIDIA) | NVIDIA Source Code License: "non-commercially … for research or evaluation purposes only" | ❌ | thispersondoesnotexist·SFHQ v1 의 뿌리 |

---

## 2. 후보별 주의점

- **SFHQ part 1~4 (회색)**: 라벨은 CC0/MIT 이지만 만드는 과정에 비상업 부품이 끼어 있음.
  - 모든 부가 **StyleGAN2(NVIDIA 비상업 코드, FFHQ 실사진 학습)** 로 "살려" 만든 것 → 학습 데이터 속 실제 얼굴과 닮을 위험(기억).
  - 1부 영감 그림 = ArtStation 작품(AAHQ, 작가 저작권), 2부 = **FaceSynthetics(비상업 R-UDA)** 와 SD 1.4 출력.
  - 랜드마크·분할 맵이 들어 있는 게 큰 장점이지만, 오너 규칙(출처까지 깨끗)엔 안 맞음 → **저장소 커밋 X**. 쓴다면 3부만, 로컬 탐색용으로만 판단(법률 검토 권장).
- **SFHQ-T2I**: MIT. CSV 의 `model` 칸으로 **Flux1.schnell(5.8만 장, Apache 가중치)** 만 골라 쓰면 가장 깔끔. SDXL(OpenRAIL++)·DALL-E 3(OpenAI 약관상 출력은 사용자 것)·Flux pro(API 약관)·Flux dev(비상업 가중치, 출력 조항 논란)는 빼는 걸 권장.
- **SynthHuman**: 상업·재배포 모두 깨끗한 유일한 "대형 렌더 데이터". 단 랜드마크 정답이 없고, 얼굴만 받으려면 앞쪽 zip(0~98,040번)만 받으면 됨. 어떤 안경·가림·조명이 들어 있는지는 직접 받아서 확인 필요(미확인).
- **Syn-Vis-v0**: CC0 이라 제일 마음 편하지만 여성·30대 전후뿐이라 다양성 부족 → 보조용.
- **FaceSynthetics / DigiFace-1M**: 품질·정답 랜드마크는 최고지만 **비상업 연구 전용** + "Results(그걸로 만든 결과·모델)"까지 상업 금지 → 시험에도 쓰지 말 것.
- **실제 인물 사진 출처**(FFHQ, MediaPipe 예제, Unsplash/Pexels, MST-E)는 오너 규칙으로 전부 제외.

---

## 3. 추천: 자동 시험(CI)에 뭘 쓸까

**1순위 = 우리가 직접 만든 가상 얼굴 세트(Apache 2.0 모델) 100~200장을 저장소에 커밋**
- 이유: 라이선스·출처가 100% 우리 손 안, 상황(자세·가림·안경·피부색·조명·여러 명·화장)을 표로 정확히 채울 수 있음, 시드·프롬프트로 재현 가능.
- CI 에는 GPU 가 없으니 **한 번 만들어 커밋**하고, CI 는 그 고정 그림으로 랜드마크 검출 → 효과 적용 → 결과 스냅샷 비교만.

**2순위(보조) = 공개 데이터 중 깨끗한 것만**
- SFHQ-T2I 에서 `Flux1.schnell` 행만 골라 다양성 보강 (MIT, 저장소에 넣으면 MIT 고지 + 출처).
- Syn-Vis-v0 이미지(CC0).
- SynthHuman 얼굴 일부(CDLA-Permissive-2.0, 넣을 땐 라이선스 문서 동봉).

**쓰지 말 것**: FaceSynthetics·DigiFace-1M(비상업), FFHQ·MediaPipe 예제·스톡 사진(실제 인물), Generated.photos 무료·this-person-does-not-exist(개인용·재배포 금지), GANDiffFace·SynFace(학술 전용·라이선스 없음), SDXL Turbo·FLUX.1-dev(비상업 가중치), SFHQ v1(출처 회색).

---

## 4. 우리 가상 얼굴을 직접 만드는 방법

### 4-1. 모델 고르기
- 글→그림: **FLUX.2 [klein] 4B**(Apache, 13GB VRAM) 또는 **Z-Image-Turbo**(Apache, 16GB) 또는 **FLUX.1-schnell**·**Qwen-Image**.
- 같은 얼굴로 상황만 바꾸기(가장 중요): **Qwen-Image-Edit-2509** 또는 **FLUX.2 klein 4B 의 참조 편집** — 한 사람 기준 그림에 "검은 뿔테 안경 씌우기", "왼손으로 입 가리기", "마스크", "역광", "어두운 방" 등을 덧붙여 **같은 사람의 변형 세트**를 만듦 → 효과가 상황마다 흔들리는지 비교하기 좋음.
- 만들기는 개인 GPU PC 또는 클라우드 GPU 1회. (클라우드 GPU 약관도 출력물 권리를 제한하지 않는지 확인.)

### 4-2. 상황 표(부품 × 값) — 고정 목록이 아니라 조합 생성
| 축 | 값 예시 |
|---|---|
| 피부색 | **MST 1~10** (CC BY 4.0 색 견본을 프롬프트 설명·사후 검사 기준으로) |
| 나이 | 20대·30대·40대·50대·60대+ (**성인만**) |
| 성별 표현 | 여성·남성·중성적 |
| 고개 | yaw −60~+60°, pitch −30~+30°, roll −30~+30° |
| 가림 | 손(입·볼·눈), 앞머리, 마스크, 컵·휴대폰 |
| 안경 | 없음·뿔테·무테·선글라스·두꺼운 렌즈 |
| 조명 | 정면 밝음·어두움·역광·측광·형광등·색 조명 |
| 화장 | 없음·자연·진한 눈화장·립·이미 볼터치 있음 |
| 기타 | 여러 명(2~4명), 수염, 모자·헤어밴드(귀 효과 겹침), 피어싱, 흐림·노이즈 |

### 4-3. 코드로 늘리는 부분 (GPU 불필요, CI 에서도 가능)
- roll: 그림 회전 / 조명: 감마·노출·역광 합성 / 흐림·노이즈·JPEG 압축 / 여러 얼굴: 만든 얼굴 2~4장을 한 장에 합성.
- 정확한 각도·정답 랜드마크가 필요하면 **MakeHuman/MPFB(Blender)** — 내보낸 모델·기본 에셋 **CC0**(코드는 AGPL/GPL 이지만 결과물은 CC0, 사용자 기고 에셋은 CC-BY 일 수 있어 제외) → 3D 머리를 원하는 yaw/pitch/roll 로 렌더하고 정점 좌표를 정답 랜드마크로.

### 4-4. 안전·기록 규칙
1. 프롬프트에 항상 "adult, age 25–60" 넣고, 아이·교복·미성년 느낌 낱말은 금지. 만든 뒤 사람이 한 번 훑고, 어려 보이는 건 버림.
2. **실존 인물·연예인 이름 프롬프트 금지** (우연히 닮을 위험 최소화). 닮아 보이면 버림.
3. `tests/fixtures/faces/manifest.csv` 에 그림마다 모델 이름·버전·라이선스·프롬프트·시드·상황 태그 기록.
4. 같은 폴더에 `LICENSE`/`NOTICE` — "자체 생성 가상 인물, FLUX.2 klein 4B(Apache-2.0) 등으로 생성, 실제 인물 아님" + 외부에서 가져온 것(SFHQ-T2I MIT 고지, Syn-Vis CC0, SynthHuman CDLA 문서) 각각.
5. 용량: 512px JPEG 장당 ~50KB × 200장 ≈ 10MB → 그냥 커밋 가능. 더 크면 Git LFS.
6. 참고: AI 출력물은 저작권이 안 생길 수 있어서(미국 저작권청 입장) 남이 가져가도 막기 어렵지만, 우리 시험용이라 문제 없음.

---

## 5. 출처
- FaceSynthetics: https://github.com/microsoft/FaceSynthetics · LICENSE https://raw.githubusercontent.com/microsoft/FaceSynthetics/main/LICENSE.txt
- DigiFace-1M: https://github.com/microsoft/DigiFace1M · LICENSE https://raw.githubusercontent.com/microsoft/DigiFace1M/main/LICENSE
- SynthHuman/DAViD: https://github.com/microsoft/DAViD · https://raw.githubusercontent.com/microsoft/DAViD/main/LICENSE-CDLA-2.0.txt
- SFHQ: https://github.com/SelfishGene/SFHQ-dataset · LICENSE https://raw.githubusercontent.com/SelfishGene/SFHQ-dataset/main/LICENSE · Kaggle API (부별 라이선스·설명) https://www.kaggle.com/api/v1/datasets/view/selfishgene/synthetic-faces-high-quality-sfhq-part-1
- SFHQ-T2I: https://github.com/SelfishGene/SFHQ-T2I-dataset · https://www.kaggle.com/datasets/selfishgene/sfhq-t2i-synthetic-faces-from-text-2-image-models
- Syn-Vis-v0: https://huggingface.co/datasets/retowyss/Syn-Vis-v0
- Generated.photos 약관: https://chat.icons8.com/hc/generated-photos/articles/7872726-generated-photos-terms-and-conditions
- this-person-does-not-exist: https://this-person-does-not-exist.com/en
- FFHQ: https://github.com/NVlabs/ffhq-dataset · StyleGAN2-ADA LICENSE https://raw.githubusercontent.com/NVlabs/stylegan2-ada-pytorch/main/LICENSE.txt
- GANDiffFace: https://github.com/PietroMelzi/GANDiffFace · SynFace: https://github.com/haibo-qiu/SynFace
- MediaPipe 노트북: https://github.com/google-ai-edge/mediapipe-samples (face_landmarker python 노트북)
- Unsplash: https://unsplash.com/license · Pexels: https://www.pexels.com/license/
- MST: https://skintone.google/get-started · https://skintone.google/mste-dataset
- FLUX.1-schnell: https://huggingface.co/black-forest-labs/FLUX.1-schnell · FLUX.2 klein 4B: https://huggingface.co/black-forest-labs/FLUX.2-klein-4B · FLUX.1-dev 라이선스: https://huggingface.co/black-forest-labs/FLUX.1-dev/blob/main/LICENSE.md
- Qwen-Image: https://huggingface.co/Qwen/Qwen-Image · Qwen-Image-Edit-2509: https://huggingface.co/Qwen/Qwen-Image-Edit-2509 · Z-Image-Turbo: https://huggingface.co/Tongyi-MAI/Z-Image-Turbo
- SDXL base: https://huggingface.co/stabilityai/stable-diffusion-xl-base-1.0/blob/main/LICENSE.md · SDXL Turbo: https://huggingface.co/stabilityai/sdxl-turbo
- MakeHuman 라이선스: https://static.makehumancommunity.org/about/license.html
