# 0024. AI 지우기: 보낼 사진 그대로 띄워 칠하고, 칠한 곳만 투명한 PNG 마스크를 서버로

- 상태: 채택 (2026-12-21)

## 맥락

AI 탭 다음 단계(TABS_SPEC '지우기')는 사진에서 지나가는 사람·물건을 손가락으로 칠해 지우는 기능이다.
OpenAI 이미지 고치기(`POST /v1/images/edits`)는 `mask` 를 받는다. 확인한 규칙(2026-12-21):

- openai-python `src/openai/resources/images.py` 의 `edit(mask=)` 설명: "An additional image whose fully transparent
  areas (e.g. where alpha is zero) indicate where `image` should be edited. If there are multiple images provided, the
  mask will be applied on the first image. Must be a valid PNG file, less than 4MB, and have the same dimensions as `image`."
- OpenAI 이미지 생성 가이드(developers.openai.com/api/docs/guides/image-generation): GPT 이미지의 마스크는 "entirely
  prompt-based" 이고 모델이 마스크를 참고로 쓰므로 모양을 정확히 따르지 않을 수 있다.
- 같은 문서의 레퍼런스: `mask` 와 `markup` 은 같이 못 쓴다.

## 결정

- ssot 템플릿 `erase` (목록 밖 `listed: false`, 사진 칸 하나, 더 적는 말 없음, 결과 크기 `match`, 만 14세 미만 숨김) 에
  새 칸 `mask: true`. 생성기가 '마스크 템플릿은 사진 칸 하나·더 적는 말 없음'을 검사하고 앱·서버 목록에 `mask` 를 싣는다.
- 서버: multipart 에 `mask` 파일 하나. 마스크 템플릿이면 꼭 있어야 하고(400 `mask_required`), 다른 템플릿이면 거절
  (`mask_not_allowed`). PNG · 첫 사진(PNG)과 같은 가로·세로 · 투명도(색 종류 4·6 또는 IDAT 앞 tRNS) · 4MB 미만이 아니면
  `bad_mask`. 모두 크레딧을 빼기 전에 막는다. 마스크는 사진과 같이 암호화 저장(`ai/<작업>/mask.png`)하고 24시간 뒤 같이 지운다.
- 앱: 붓 화면이 **서버로 보낼 PNG(긴 변 2048 이하로 줄인 것) 자체를 띄운다**. 그래서 화면 좌표(0~1)와 보낼 사진 픽셀이
  1:1 로 맞는다 (원본 파일을 띄우면 EXIF 회전·크기 차이로 칠한 자리가 어긋날 수 있다). 칠한 선은 사진 기준 0~1 좌표와
  '짧은 변 대비 굵기'로 기억하고, 보낼 때 그 PNG 크기로 마스크를 그린다: 전체 불투명 검정 → 칠한 곳만 `BlendMode.clear`
  (안티에일리어스 끔 — 가장자리에 반투명이 섞이지 않게).
- 칠하기 전엔 [지우기]가 흐리다 (알림을 띄우면 아래 버튼을 4초간 가려서 쓰지 않는다 — 시험이 잡은 실제 문제).
- 안내 문구에 '둘레가 조금 같이 바뀔 수 있어요'를 적는다 (GPT 이미지 마스크가 참고용이라서, 문서 근거).

## 결과

- 지우기는 1크레딧, 결과·보관함·신고 흐름은 다른 AI 템플릿과 같다.
- 확인 못 한 것: 실제 OpenAI 호출로 지운 품질(키·비용이 들어 시험에서는 가짜 편집기). 큰 사진에서 마스크 PNG 크기 —
  흑백 두 값이라 압축이 잘 돼 4MB 안일 것으로 보지만 실기기 사진으로 재 볼 것.
- 다음: 칠한 곳 확대/이동(두 손가락), 지우개(칠 일부 빼기), 글자 바꾸기(조사 뒤).
