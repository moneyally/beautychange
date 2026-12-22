# AI 글자 바꾸기 조사 (2026-12-22)

사진 속 글자(간판·컵 홀더·메뉴판·케이크 토퍼·티셔츠·휴대폰 화면)를 새 글자로 바꾸되 글꼴·원근·빛은 그대로 두는 기능.
결론: **지금 서버의 OpenAI 이미지 편집(마스크) + 기기 안 글자 읽기(OCR)** 가 가장 현실적. 한글 정확도는 공식 보장이 없어서
**결과를 다시 읽어 새 글자와 맞는지 확인하는 단계가 필수**.

## 1. OpenAI (developers.openai.com/api/docs/guides/image-generation, image-prompting?model=gpt-image-2.6)

- 마스크 편집 됨. 단 "Masking with GPT Image is entirely prompt-based" — 마스크 모양을 정확히 따르지 않을 수 있다 (마스크 밖도 바뀔 수 있음).
- 글자 한계 원문: "can still struggle with precise text placement and clarity". **한글 언급 없음 [미확인]** (언론 보도만 있음).
- 현 모델은 `input_fidelity` 를 빼라고 함 ("For gpt-image-2, omit this parameter").
- 프롬프트 요령(같은 가이드): 넣을 글자는 따옴표, 위치·글꼴 모양 적기, 다른 글자 넣지 말 것, "Do not change anything else".
- 오래 걸리면 최대 2분 → 진행 표시 필요. 한 장 고정 가격 없음(토큰 요금) → 실제 호출로 재서 크레딧 정하기.

## 2. 오픈소스 (한국어 품질·라이선스)

| 모델 | 라이선스 | 한국어 | 상업 |
|---|---|---|---|
| AnyText / AnyText2 | 코드 Apache-2.0, 가중치 [미확인] | 인식 정확도 0.001 / 0.09 (STELLAR 논문 표) | 품질 부족 |
| STELLAR (arXiv 2511.09977) | 코드 MIT, 학습 데이터에 CC BY-NC 섞임 | 한국어 전용 체크포인트 0.80 | 가중치 상업 사용 [미확인] |
| TextDiffuser-2 | 연구 전용 | [미확인] | 불가 |
| Qwen-Image-Edit | Apache-2.0 | 중·영만 명시 | 가능 (한국어 [미확인]) |
| FLUX.1 Kontext dev | 비상업 | [미확인] | 무료 가중치 불가 |

→ 지금은 자체 모델을 돌리지 않는다 (서버 GPU 없음, 라이선스 불명확). STELLAR 상업 허락이 확인되면 다시 본다.

## 3. 경쟁 앱

- Picsart: 글자를 자동으로 찾아 표시 → 탭해서 고름(붓으로 보정) → 새 글자 입력 → 글꼴은 맞추거나 고름. 유료.
- Photoshop: 생성형 채우기에서 FLUX Kontext Pro, 원래·새 글자를 따옴표로.
- Canva Grab Text: 글자를 편집 가능한 상자로 바꿈 (라틴만이라는 요약, 본문 접근 거부 [미확인]).
- 메이투·스노우·B612: 글자 전용 기능 못 찾음 [미확인].

## 4. 우리 흐름 (제안)

1. 사진 고르기 → 기기 안 OCR 이 글자 상자를 띄움, 탭해서 고름. 놓친 글자는 기존 '지우기' 붓으로 칠함.
   - Android ML Kit Text Recognition v2: 한국어 지원, 상자·꼭짓점·회전 제공 (앱 내장 ≈ 4MB, Play 서비스 ≈ 260KB).
   - iOS Vision: iOS 16(Revision3)부터 `ko-KR` (WWDC22). 실행 때 `supportedRecognitionLanguages()` 로 확인.
2. 원래 글자는 OCR 로 미리 채우고, 새 글자만 입력. 글자 수 차이가 크면 "모양이 달라질 수 있어요".
3. 서버: 마스크 = 글자 상자보다 조금 넓게, 프롬프트에 원래·새 글자와 "keep font, color, perspective, lighting. Do not change anything else". 2장.
4. 검증: 결과를 OCR 로 다시 읽어 새 글자와 다르면 숨기거나 다시 만들기. **마스크 영역만 원본 위에 다시 합쳐** 얼굴·배경 변형을 막음 (제안).
5. 원본과 나란히 비교 → 저장.

## 5. 막을 것

- 신분증·영수증·서류·지폐·간판 상호(상표) 글자 바꾸기 = 위조·사칭 우려 → 템플릿 규칙과 서버 프롬프트에서 거절, 신고 경로 그대로.
