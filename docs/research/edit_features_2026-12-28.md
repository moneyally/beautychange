# 다른 편집 기능 더 넣을까 — 조사 (2026-12-28)

오너: "다른 편집 기능 넣을지 조사 좀". 지금 앱 도구 85개(ssot/tools.yaml)와 2025~2026년에 남의 앱이 새로 낸 것을 맞대 봤다.
예전 조사(`competitor_features_2026-12.md`)의 '없는 것' 표는 거의 다 만들었다(자르기·AI 지우개·확장·머리색·글자·스티커·콜라주·영상·여러 장 보정·보정값 저장).

## 지금 있는 것 (묶음별 개수)

뷰티 14 · 얼굴형 26 · 몸 4 · 메이크업 11 · 조정 10 · 필터 6 · 편집 7 · 꾸미기 6 · AI 7.
조정(`adjust.basic`) 칸: 밝기·대비·노출·하이라이트·그림자·채도·생동감·색온도·색조·선명도(clarity)·페이드.

## 남이 새로 낸 것 (확인한 것만)

| 기능 | 누가 | 언제 | 출처 |
|---|---|---|---|
| 안개 걷기(Dehaze)·잡동사니 줄이기(Simplify) | VSCO AI Lab | 2026-03 | 9to5mac |
| 말로 고치기(Prompt) | VSCO | 2026-01 | 9to5mac·PetaPixel |
| 지우기(Remove), 그림자·반사까지 같이 고름 | VSCO 2025-10, Lightroom | 2025~ | Engadget·Adobe |
| 유리 반사 지우기 | Lightroom, 갤럭시 '반사 지우기' | 2025~ | Adobe·Samsung |
| 한 번 눌러 고치기 제안(사진마다 다름) | Lightroom 빠른 작업, 갤럭시 편집 제안 | 2025~ | Adobe·Samsung |
| 사람·하늘·배경을 알아보는 '적응형' 프리셋, 부분 보정(마스크) | Lightroom | 2025-02 | Adobe |
| 눈 뜨게·표정 고치기 | YouCam(AI Retake) | — | YouCam 스토어 |
| 화장 고치기, AI 네일, 내 취향 학습(Style DNA) | Meitu·Picchi | 2026 | Meitu |

## 추천 (위에서부터)

1. **조정에 '안개 걷기·결 살리기·또렷하게(샤픈)' 3칸** — 폰에서 바로(셰이더), 무료. 남들 다 있고 우리만 없다. 비용 0, 작음.
2. **부분 보정: 사람만·머리만·옷만·배경만 골라 밝기·색** — 이미 쓰는 사람 가르기 모델(머리·얼굴 피부·몸·옷·배경 6칸)로 된다. '옷 색 바꾸기'도 같이 나온다.
   하늘만은 이 모델에 칸이 없어 따로 (색으로 찾는 길은 오탐이 많아 미룸).
3. **사진 보고 고치기 2~3개 제안** — 어두우면 '밝게', 역광이면 '얼굴 살리기', 얼굴이 있으면 '피부' 처럼 기존 도구 묶음을 사진에 맞춰 띄움. AI 비용 0.
4. 유리 반사 지우기 — 서버 AI(그림 생성)라 비용·품질 확인이 먼저. 나중.
5. 눈 뜨게·표정 — 실제 얼굴을 지어내서 바꾸는 일이라 안 한다(얼굴 평가·조작 원칙, 설계서 0장).

## 안 하는 것

- AI 네일·3D 피규어 같은 유행 한 번짜리 → AI 템플릿(서버에서 추가)으로 충분.
- 내 취향 학습 → 소담 취향 기억 + '이 사진 색감 따라하기' + 내 보정값 저장으로 이미 있음.

## 출처
- [VSCO 안개 걷기·잡동사니 줄이기 (9to5mac, 2026-03)](https://9to5mac.com/2026/03/26/vsco-expands-ai-lab-editing-tools-with-five-new-photo-filters/)
- [VSCO 말로 고치기 (PetaPixel, 2026-01)](https://petapixel.com/2026/01/29/vsco-prompt-ai-lab/)
- [VSCO 지우기 (Engadget)](https://www.engadget.com/apps/vsco-adds-its-first-ai-powered-photo-editing-tool-170000055.html)
- [Lightroom 모바일 새 기능 (Adobe)](https://helpx.adobe.com/sk/lightroom/mobile/whats-new/whats-new-in-adobe-lightroom-on-mobile.html)
- [갤럭시 편집 제안·반사 지우기 (Samsung)](https://www.samsung.com/ca/support/mobile-devices/edit-suggestion-for-photos-on-the-galaxy-s24/)
- [갤럭시 Photo Assist (Samsung)](https://www.samsung.com/ca/support/mobile-devices/how-to-use-photo-assist-to-edit-photos-on-samsung-galaxy-devices/)
- [Meitu 2026 발표](https://www.meitu.com/en/media/438)
- [YouCam Makeup (AI Retake)](https://apps.apple.com/us/app/youcam-makeup-face-editor/id863844475)
