# 인스타그램·메타 조사 2차: 화면·글꼴·필름 (2026-12-25)

오너 요청: '인스타 느낌 카메라 + 글꼴·필터·필름으로 리모델링, 메타부터 조사'. 1차 조사(`meta_instagram_tech_2026-12-23.md`, `instagram_filter_catalog_2026-12-23.md`,
`film_trends_2026-12-23.md`, `camera_ui_refs_2026-12-23.md`)에서 빈 곳 — 2026년 화면, 글꼴, 필름 카메라 앱 — 을 채웠다.
앱스토어 공개 화면은 작업 환경에서만 봤고 저장소에 넣지 않는다.

## 확인한 것

| 무엇 | 내용 | 출처 (급) |
|---|---|---|
| 브랜드 새 단장 (2026-08-13) | 10년 만. 글꼴 셋: Instagram Sans(손질)·Pen(손글씨, 개발 중)·Mono(고정폭). 주황-보라 그라데이션은 덜 쓰고 빛 샘처럼. '비켜서는' 화면, 여백 더, 밀착 인화·메모 같은 **사진 만드는 과정**을 무늬로 | Meta 디자인 글 https://www.meta.com/design-at-meta/blog/the-new-instagram-brand-identity/ (공식, 짧음) · https://www.itsnicethat.com/features/behind-instagrams-first-major-refresh-in-10-years-partnership-130826 (메타 협찬 기사) · https://www.creativeboom.com/news/instagram-reveals-its-first-brand-refresh-in-10-years-with-a-new-wordmark-and-three-typefaces/ |
| 찍은 뒤 화면 | 검은 바탕 위 둥근 사진 한 장이 거의 전부. 오른쪽 세로로 글자·스티커·음악·효과·더보기 동그라미. 아래는 알약 단추 두 개 + 화살표. 글자는 작고 좁은 글씨를 왼쪽 아래에, 손으로 그은 낙서 | 앱스토어 화면 460.0 (2026-12-22, 직접 봄) |
| 홈 | 아래 탭이 떠 있는 알약 모양 | 같음 |
| Edits 카메라 | 왼쪽 세로 도구, 셔터 위 배율 알약, 셔터 옆 한 줄(플래시·보정·전환·화질) | 앱스토어 화면 460.0 (2026-12-21, 직접 봄) |
| Edits 새 기능 | 붓 24가지 낙서, 사진을 종이 틀·CD 케이스에, 새 글꼴 | 같은 판 새 기능 글 |
| 효과 고르기 | 내 사진에 입힌 카드 줄(캐러셀). AI 효과 30여 개 중 Night Flash·Disposable 은 빛만 살짝, 미국만 | https://about.instagram.com/blog/announcements/new-ai-effects-in-instagram-stories (공식) |
| Instants (2026-05-13) | 열면 바로 카메라. 올리기·보정 없음, 글 한 줄만. 하루 뒤 사라짐 | https://about.fb.com/news/2026/05/instants-share-in-the-moment/ (공식) |
| 스토리 글자 | 2024-08 추가: Poster·Journal·Signature·Editor·Bubble·Deco·Squeeze. 글을 꾸며 주는 'Text restyle'은 공식 | 목록은 제3자 https://copyfont.com/blogs/instagram-new-logo-font , restyle 은 공식 https://about.instagram.com/blog/tips-and-tricks/how-to-use-instagram-stories |
| 게시물 필터 | 예전 필터가 거의 그대로. **입자·필름 막대가 없다** | https://socialrails.com/blog/instagram-filters-guide (제3자, 2026-07) |
| 필름 카메라 앱 | 필터가 아니라 **카메라를 고른다**. 색 + 별빛·이중 노출 같은 부속, 테두리·날짜까지 한 벌. 또 하나는 필름 통 카드 + 막대 2개(질·톤), '덜 만지고 더 찍기' | 앱스토어 화면 id1422471180·id6472954208 (직접 봄) |

## 못 찾은 것

- 2026년 스토리 **찍기** 화면의 공식 그림(앱스토어엔 찍은 뒤 화면만). 지금 배치는 2020~21년 화면과 오너 스크린샷이 근거다.
- 스토리 글꼴의 공식 목록, 한글 지원 여부. Instagram Sans·Pen·Mono 의 사용 조건(내려받는 곳이 없다 → 못 쓰는 것으로 본다).
- 필터·글꼴 인기 순위.

## 우리 필터를 재 보니

실제 저장 코드로 같은 사진(`cafe_snap`)에 묶음 8가지를 입혀 원본과의 평균 색차(ΔE76, 192×288)를 쟀다. 그림: `docs/design/remodel/looks_now.webp`
(왼쪽부터 원본·일회용·디카·즉석·필름 띠·밤거리·흑백·새벽·말간).

| 흑백 사진관 | 일회용 | 새벽 빛 | 디카 | 밤거리 | 말간 셀카 |
|---|---|---|---|---|---|
| 14.1 | 10.9 | 9.0 | 7.7 | 3.7 | 1.2 |

입자·빛 샘·날짜·테두리가 같이 들어간 것은 한눈에 다르고, 색만 바꾼 것은 원본과 거의 같다. **필터 수가 모자란 게 아니라 한 번에 달라지는 폭이 모자라다.**
디카는 수치는 높아도 '플래시 터진' 느낌이 약하다: 배경이 어두워지지 않고, 옛 디카의 과한 또렷함·색 노이즈가 없다. (사진 한 장으로 잰 값이라 여러 장으로 다시 잰다.)
