# 겨울·연말·밤·데일리 필터 조사 + 새 필터 후보 30개 (2026-12-26, 웹 조사)

대상은 한국 10~20대 여성용 셀카·사진 앱이야. 얇은 카테고리(계절 6, 밤 7, 데일리 7)를 채우는 게 목적이야.
근거는 웹 검색 요약과 직접 읽은 페이지야. 검색 요약으로만 본 내용은 **(검색 요약)** 이라고 붙였어.
레시피 숫자는 전부 **제안값**이야. `bc_tool lut bake/verify` 로 굽거나 기존 135개와 겹침(ΔE)을 재 본 적은 없어.
다른 앱·필름의 상표 이름은 화면 이름에 쓰지 않았어 (`ssot/filters.yaml` 이름 규칙).
네이버는 AI 수집 금지라 안 열었어. 인스타그램도 안 긁었어.
읽기를 막은 사이트(Adobe 도움말 403, PetaPixel 403)는 다시 시도하지 않고 검색 요약만 썼어.

## 0. 결론

- **겨울 사진은 '차갑고 하얗게' 와 '따뜻하고 포근하게' 두 갈래야.**
  - 눈 사진: 노출은 +1~2 올리고, 색온도는 파랑 쪽(−20)·색조는 초록 쪽(−20), 마지막에 그레인 ([영뽀또 2024-12](https://maily.so/0photo/posts/3jrkp67eo51)).
  - 실내·연말: 주황·노랑을 올려 파란 겨울빛을 덮는 포근한 톤 ([123presets](https://123presets.com/blogs/blog/secret-to-that-perfect-cozy-photos), 판매 업체 글).
  - 따뜻한 실내 빛과 차가운 바깥 눈을 대비시키는 연출도 나와 ([HitPaw](https://edimakor.hitpaw.com/video-editing-tips/ai-snow-trend-prompt.html), 홍보 글, 검색 요약).
- **연말은 금빛 트리 조명이 기본이야.** 금빛 조명·금색 오너먼트, 일부러 흔들어 번진 전구, 플래시 컷, 빨간 니트 포인트 ([하퍼스바자 2025-12-10](https://www.harpersbazaar.co.kr/article/1893284)).
- **2026~27 색:** 핀터레스트 2026 팔레트는 쿨 블루·제이드·플럼 누아르·와사비·퍼시먼이야. "glacier aesthetic" 검색이 +35% 늘었어 ([Pinterest](https://newsroom.pinterest.com/news/from-cool-blue-to-persimmon-meet-the-2026-pinterest-palette/), 수치는 검색 요약).
  팬톤 2027 올해의 색은 아쿠아 스플래시(청록)이고 2026-12-01에 발표됐어 ([Dezeen](https://www.dezeen.com/?p=2390397), [FashionUnited](https://fashionunited.com/news/fashion/what-is-pantones-color-of-the-year-2027-meet-aqua-splash/2026120176035)).
- **밤 셀카 유행은 '정면 플래시'야.** 하이라이트 날림, 배경 급히 어둡게, 약한 그레인, 살짝 차가운 색 ([Picsart 2026-05-20](https://picsart.com/blog/ai-flash-filter-trend/)).
  우리는 이미 `digicam_night`·`digicam_flash` 가 있어서, 밤 후보는 **조명 종류별로 피부를 지키는 필터** 쪽으로 잡았어.
- **경쟁 앱:** SNOW·B612는 설명에 "필터도 실시간 업데이트, 시즌 한정 배포"라고 써 있어. 앱 버전은 1~2주 간격으로 나와.
  라이트룸 프리미엄 프리셋은 앱이 나올 때마다 같이 갱신돼. VSCO는 몇 달에 한 번 프리셋 시리즈를 내.
  새 필터에 '새로' 표시를 어떻게 붙이는지는 공식 자료를 **못 찾았어.**

## 1. 한국 10~20대 겨울 색감 (장면별)

| 장면 | 사람들이 쓰는 말 | 색 설명 (레시피 연산으로 옮김) | 근거 |
|---|---|---|---|
| 눈 오는 날 셀카 | 눈 오는 날, 겨울 감성 필터 | 노출 +(눈 때문에 사진이 어둡게 나옴), WB 쿨, tint 초록 쪽 살짝, 채도 ↓, 고운 그레인 | [영뽀또](https://maily.so/0photo/posts/3jrkp67eo51), [Canon](https://www.usa.canon.com/learning/training-articles/training-articles-list/photographing-snow) |
| 하얀 눈 그대로 | (보정 팁) | 그늘의 눈은 색온도가 높아 파랗게 나와. 파란 기를 덜어 흰색으로 맞춤 = WB 살짝 웜 + 노출 + | [DCW](https://www.digitalcameraworld.com/photography/photo-editing/this-is-why-your-snow-images-look-blue-yellow-or-green-and-this-is-how-to-fix-them-after-you-take-the-shot), [NYIP](https://www.nyip.edu/photo-articles/archive/getting-rid-of-winter-blues) (검색 요약) |
| 겨울 풍경(갤럭시 팁) | 겨울철 색감 보정 | 그림자 +100, 밝기 +15, 채도 +20, 짙은 남색 채도 +15·밝기 −15 (갤럭시 단위) → 그림자 크게 올림, 남색 진하게 | [삼성 커뮤니티 2023-12-28](https://community.samsung.com/kr/conversations/%EA%B0%A4%EB%9F%AD%EC%8B%9C-z/%EC%83%89%EA%B0%90-%EB%B3%B4%EC%A0%95-%EA%BF%80%ED%8C%81-13-%EA%B2%A8%EC%9A%B8%EC%B2%A0-%EC%83%89%EA%B0%90-%EB%B3%B4%EC%A0%95-%ED%8C%81/r1_24925420) |
| 크리스마스 트리 앞 | 연말 필터, 트리 인생샷 | 하이라이트 금빛(hue 40~50), WB 웜, 빨강 강조, 블룸(전구 번짐) | [하퍼스바자](https://www.harpersbazaar.co.kr/article/1893284) |
| 연말 가족·친구 컷 | 필카 느낌, 캠코더 | 35mm 필름 쪽: 따뜻하게, 자연스러운 그레인, 그림자 살짝 바램, 부드러운 대비. 캠코더 쪽: 옅은 안개, 흐린 디테일, 주황 날짜. "한 장에 한 효과만" 권함 | [YouCam 2026-11-02](https://www.perfectcorp.com/consumer/blog/photo-editing/y2k-film-look-holiday-photos-2026) (홍보 글) |
| 밤 외출·파티 | 플래시, 밤 감성 | 얼굴 하이라이트 날림, 배경 거의 검정, 약한 그레인, 살짝 쿨 | [Picsart](https://picsart.com/blog/ai-flash-filter-trend/), [CapCut](https://www.capcut.com/resource/direct-flash-photo-look) (검색 요약) |
| 눈 내리는 밤 | 눈 내리는 밤 | 어두운 배경 + 따뜻한 빛 + 눈 효과(움직임). 따뜻한 금빛과 차가운 파란 하이라이트가 섞인 가로등 둘레 | [o2u 2025-11-10](https://view.o2u.kr/겨울-사진-어플-메이투-ai-보정-필터-효과/) (홍보 글), [HitPaw](https://edimakor.hitpaw.com/video-editing-tips/ai-snow-trend-prompt.html) (검색 요약) |
| 일상 셀카 | 아이폰 감성, 필카 느낌 | 앞선 조사와 같아: 옛폰(차갑거나 핑크), 디카(살짝 흐림·회색빛 배경), 뽀용(우윳빛·핑크 볼) | `korean_feed_looks_2026-12-25.md`, `film_trends_2026-12-23.md` |
| 셀카 구도 | 눈 근접샷, 0.5배 | 색보다 구도가 유행(눈썹 위까지 붙여 찍기·0.5배 하이앵글) | [한국경제 2025-10](https://www.hankyung.com/article/2025102245397), [GQ 2025-06](https://www.gqkorea.co.kr/2025/06/27/%EC%97%90%EC%8A%A4%ED%8C%8C%EB%8F%84-%EC%93%B0%EB%8A%94-%EB%B9%84%EB%A6%AC%EC%96%BC-%EC%95%84%EC%9D%B4%EB%8F%8C%EB%93%A4%EC%9D%B4-%EC%8F%98%EC%95%84%EC%98%AC%EB%A6%B0-%EA%B0%90%EC%84%B1-%EC%82%AC/) (검색 요약) |
| 2027 셀카 방향 | — | "점점 우연히 찍힌 듯", 어색한 크롭·흔들림·얼굴 반쯤 가림. 조명 때문에 반짝이는 식당 플래시 사진 | [Dazed 2026-12-15](https://www.dazeddigital.com/beauty/article/71482/1/what-will-selfies-look-like-in-2027-ai-social-media) |

**못 찾은 것**
- 2025~26 겨울 한국 10~20대만 따로 본 **독립 조사·해시태그 수치**는 없었어.
- 겨울 색감 자료는 대부분 앱 회사 홍보 글이야 (YouCam·Filmora·CapCut·HitPaw·메이투 소개 블로그).
- 아이폰용 '겨울 레시피' 수치는 못 찾았어 ([Apple 사진 스타일 안내](https://support.apple.com/ko-kr/guide/iphone/iph629d2cd37)만 확인).
- 핀터레스트 2027 예측에는 색 팔레트가 아직 안 보였어. 미감은 'Pixiedusted'(반짝이·크리스털·무지갯빛, "whimsical fairy aesthetic" +315%)와 'Cyber Grime' 정도야 ([nss magazine](https://www.nssmag.com/en/lifestyle/47981/the-aesthetics-that-will-define-2027-according-to-pinterest), 검색 요약).

## 2. 밤 사진: 피부가 탁해지지 않게

**조명이 바뀌었어**
- 서울시는 가로등을 전부 LED로 바꾸는 중이야 (2024-01 발표, "내년까지 전면 교체").
- 색온도는 도로마다 달라: 광로·대로 4000~5000K, 소로 3000~4000K, 사대문 안 3000~3500K, 한강변 2700~3000K ([뉴데일리 2024-01-22](https://www.newdaily.co.kr/site/data/html/2024/01/22/2024012200160.html), [서울 미디어허브](https://mediahub.seoul.go.kr/archives/2010080)).
- 그래서 '주황 나트륨등' 하나만 맞춘 필터로는 부족해. **흰 LED(중립~쿨)**, **따뜻한 LED(2700~3000K)**, **형광등·편의점(초록 기)**, **네온·노래방(보라·파랑)** 을 따로 다뤄야 해 (판단).

**피부를 지키는 원칙**
1. **전체 색부터 맞추고, 피부는 덜 건드려.** 전체 WB를 먼저 맞추면 피부를 따로 손댈 일이 줄어. 살짝 덜 맞아도 사실적인 피부가 과보정보다 나아 ([Skylum](https://blog.skylum.com/how-editing-skin-tone-in-pictures/), 검색 요약).
   → 밤 필터는 기존처럼 `skin_protect: 100` 으로 둬.
2. **나트륨등(좁은 파장)은 완전히 되돌릴 수 없어.** 색온도를 크게 낮추고(2300~2800K 쪽) 남는 초록 기는 마젠타로 살짝 덜어. 이 숫자는 출발점일 뿐이야 ([UniquePhoto Q&A](https://www.uniquephoto.com/community/qa/can-i-fix-white-balance-after-the-fact-if-i-know-the-scene-was-lit-by-sodium-vapor-lamps), [StudyRaid](https://app.studyraid.com/en/read/111207/5071322/fine-tuning-white-balance-in-post), 검색 요약).
   → `white_balance temperature −0.1~−0.14, tint +0.02~+0.04`, 주황 띠(hsl 30) 채도 −.
3. **섞인 빛은 WB 하나로 다 못 맞춰.** 수은등은 파랑·보라, 형광등은 초록이야 ([UniquePhoto](https://www.uniquephoto.com/community/qa/why-do-city-lights-look-different-colors-in-photos-and-can-i-correct-them), 검색 요약).
   → 배경 색은 그대로 두고 주황·빨강 띠만 살짝 진정시켜. 우리 LUT 는 화면 전체에 같은 색이라, 피부 보호 마스크가 이 일을 해야 해.
4. **폰이 이미 노이즈를 지우면서 피부를 뭉개.** 노이즈 제거와 여러 장 합치기가 피부결을 지워 "밀랍 피부"가 돼 ([AppleInsider](https://appleinsider.com/articles/18/10/06/what-the-iphone-xs-and-iphone-xs-max-are-really-doing-to-your-selfies), [MacRumors/Halide](https://www.macrumors.com/2018/10/01/halide-iphone-xs-camera-deep-dive/), 2018년 사례).
   → 밤 필터에 `soft` 를 더 얹지 마. 그레인은 0~8로 약하게. 그레인이 너무 없으면 뭉갠 티가 나니까 아주 고운 걸 넣어 결을 흉내 내 (판단).
5. **그림자를 너무 올리면 노이즈가 드러나고, 너무 누르면 탁해져.** 그림자는 +0.06~0.12 정도로 하고, 검정은 fade 0.02~0.04로 살짝만 띄워. 대비는 +0.08 이하가 좋아 (판단).
   기존 `night_city` 는 그림자 +0.12, `digicam_night` 는 −0.3 이야.

**못 찾은 것:** 휴대폰 밤 셀카 피부를 "탁하다·회색" 기준으로 잰 연구나 측정 자료. 위 4·5번 숫자는 내 추정이야.

## 3. 경쟁 앱이 새 필터를 내는 방식

| 앱 | 확인한 것 | 출처 |
|---|---|---|
| SNOW | 설명: "이제 필터도 실시간 업데이트! 시즌 한정 배포되는 트렌디 필터를 놓치지마세요". 스티커는 "매일매일 업데이트되는 수천가지". 버전: 11/11·11/18·11/27·12/11·12/17 → 1~2주 간격. 최근 노트엔 겨울·크리스마스 필터 언급 없음 | [App Store KR](https://apps.apple.com/kr/app/snow/id1022267439) |
| B612 | "매일매일 업데이트되는 트렌디한 이펙트, 필터, 스티커", "시즌 한정 배포되는 트렌디 필터". 버전 노트는 SNOW와 거의 같음(같은 회사). 시즌 필터 날짜·목록은 노트에 없음 | [App Store KR](https://apps.apple.com/KR/app/id904209370) |
| Foodie | 한국 설명: "서른개가 넘는 전문 라이브 필터". 다른 나라 등록 정보엔 "매달 신규 필터·필터 순위", 일본판엔 150종 넘는 필터가 매달 갱신된다고 나와 (검색 요약). 최근 노트는 일괄 편집·AI 지우개 | [App Store KR](https://apps.apple.com/kr/app/foodie-%ED%91%B8%EB%94%94-%ED%95%84%EB%A6%84-%EC%B9%B4%EB%A9%94%EB%9D%BC-%ED%95%84%ED%84%B0-%EB%A0%88%EC%8B%9C%ED%94%BC/id1076859004), [App Store LU](https://apps.apple.com/lu/app/id1076859004?l=en-gb) |
| Ulike | 앱 내 구입에 "필터 무료제공 (기간한정) ￦0"(기간 한정 무료 필터). 버전 노트는 같은 일반 문구 반복 | [App Store KR](https://apps.apple.com/KR/app/id1398796436) |
| 메이투 | 설 연휴에 '마년대집' 행사로 필터·메이크업·레시피·특수효과를 '영상 설선물'로 풀어 줌 (중국판). 국내 블로그엔 AI 필터 메뉴의 '눈 내리는 밤'·'겨울 감성' 소개 | [펑황왕](https://i.ifeng.com/c/8qgto1yeX8K) (검색 요약), [o2u](https://view.o2u.kr/겨울-사진-어플-메이투-ai-보정-필터-효과/) |
| BeautyPlus | 테마 필터 200개 이상, AR 스티커는 정기 갱신. 필터 갱신 주기·내려받기 방식은 못 찾음 | [App Store](https://apps.apple.com/app/622434129) (검색 요약) |
| 라이트룸 모바일 | 프리미엄 프리셋은 "Lightroom 릴리스마다 갱신". 묶음은 추천·프리미엄·내 프리셋. 2026-11 v12.0에 부드러운 빛 번짐 프리셋 10개, '추천'을 '인기(Trending)'로 바꿈 | [Adobe 도움말](https://helpx.adobe.com/ie/lightroom/desktop/edit-photos/presets.html), [릴리스 노트](https://helpx.adobe.com/lightroom/mobile/whats-new/adobe-lightroom-on-mobile-release-notes.html) (403이라 검색 요약) |
| VSCO | 프리셋 시리즈 출시: 2025-04 1종 → 2025-05 WE 시리즈 → 2026-06 옛 필름 팩 재출시(회원 전용) → 2026-11 데스크톱 전용 1종. 노트의 'NEW' 표시는 제품 배너에만 있음. 시즌·기간 한정 표시는 없음 | [VSCO 릴리스 노트](https://www.vsco.co/release-notes), [PetaPixel 2026-02](https://petapixel.com/2026/02/12/vsco-brings-back-beloved-film-inspired-lightroom-presets) |

**정리**
- **출시 주기:** 셀카 앱(SNOW·B612)은 앱이 1~2주마다 나오고 필터는 "실시간"으로 들어와. 편집 앱(라이트룸·VSCO)은 앱 릴리스나 몇 달 단위 시리즈로 내.
- **내려받기 vs 묶어서 배포:**
  - SNOW·B612는 "실시간 업데이트"라고 하니 서버에서 내려받는 걸로 보여. 공식 기술 문서는 못 찾았어 (추정).
  - 라이트룸은 앱 버전에 묶여 들어와.
  - VSCO는 회원 등급으로 잠그고 풀어. 앱 안 구입 목록에 $0 협업 팩이 따로 있어 ([App Store](https://apps.apple.com/us/app/vsco/id588013838), 검색 요약).
- **'새로' 표시:** 어느 앱도 공식 문서·노트에서 방식을 못 찾았어. 확인하려면 실제 앱 화면을 녹화해서 봐야 해.
- **기간 한정:** SNOW·B612 "시즌 한정", Ulike "기간한정 무료", 메이투 명절 행사로 풀기, VSCO "한정 기간" 재출시 ([PetaPixel](https://petapixel.com/2026/02/12/vsco-brings-back-beloved-film-inspired-lightroom-presets)).
- **우리 쪽 시사점 (판단):** 지금 LUT는 `apps/mobile/assets/luts/` 에 묶여 있어. 시즌 필터는 ①앱 업데이트에 묶어 넣고 날짜로 '이번 시즌' 칸에만 띄우거나 ②나중에 내려받기로 가는 두 길이 있어. ①이 지금 구조로 바로 돼.

## 4. 새 필터 후보 30개

**읽는 법**
- 레시피 연산은 `tool/lib/src/lut/recipe.dart` 이름 그대로야: `wb(t,tint)` `exp` `con` `hi`(하이라이트) `sh`(그림자) `fade` `sat` `vib` `split(그림자hue/양, 하이라이트hue/양)` `hsl[hue:채도,밝기]`.
- `fx` 는 `ssot/filters.yaml` 의 effects 와 sparkle_style 이야.
- 이름은 기존 150개 ARB 라벨과 겹치지 않게 골랐어.
- **겹침 주의**는 기존 필터와 ΔE가 가까울 수 있으니 구운 뒤 꼭 재 보라는 표시야.
- 밤·계절 후보는 전부 `skin_protect: 100` 을 추천해.

### 계절 (겨울·연말) 12

| # | id (제안) | 이름 | 레시피 | 장면 | 근거 |
|---|---|---|---|---|---|
| 1 | season_firstsnow | 첫눈 | exp +0.15, hi −0.15(눈 결 남김), wb(−0.06, −0.02), sat −0.08, sh +0.06 / fx grain 6 | 눈 오는 날 길거리 셀카 | 영뽀또 |
| 2 | season_snowwhite | 하얀 눈 | exp +0.22, hi −0.2, wb(+0.03, 0)(그늘 파란 기 덜기), con +0.04, vib +0.05 | 눈 쌓인 풍경·눈사람, 파랗게 나온 사진 고치기 | Canon·DCW |
| 3 | season_frost | 서리 | wb(−0.08, +0.01), sat −0.22, fade 0.03, split(220/.04, 190/.06), con −0.04 — **겹침 주의: season_winter** | 은빛·회색 겨울 아침 | 핀터레스트 쿨 블루 |
| 4 | season_glacier | 빙하 | exp +0.08, split(215/.06, 195/.09), sat −0.1, hsl[200:+0.1] | 하늘·얼음·흰 니트, 맑고 옅은 파랑 | 핀터레스트 glacier +35% |
| 5 | season_treelight | 트리 불빛 | wb(+0.1, +0.02), split(30/.03, 45/.1), hsl[120:−0.12], sh +0.05 / fx bloom 22 — **겹침 주의: season_holiday** | 트리 앞 인물, 금빛 전구 번짐 | 하퍼스바자 |
| 6 | season_market | 크리스마스 마켓 | wb(+0.08, 0), con +0.08, hsl[0:+0.12, 130:+0.06], split(200/.05, 40/.06) / fx sparkle 18 cross | 밤 장식 거리, 빨강·초록 전구 | 하퍼스바자·HitPaw |
| 7 | season_fireplace | 벽난로 | wb(+0.14, −0.02), hsl[30:+0.08, 50:+0.06], con −0.05, hi −0.12, fade 0.02 | 실내 홈파티·담요·코코아 | 123presets |
| 8 | season_knit | 니트 | wb(+0.05, +0.01), sat −0.1, con −0.08, sh +0.08, fade 0.025, split(30/.02, 45/.03) | 니트·목도리 일상, 크림빛 저채도 | YouCam 35mm 결 |
| 9 | season_champagne | 샴페인 | exp +0.05, split(330/.04, 50/.08), vib +0.06, con +0.04 / fx sparkle 15 gold | 연말 파티·건배, 금빛 하이라이트에 분홍 그림자 | 하퍼스바자 금색 |
| 10 | season_sunrise | 해돋이 | split(230/.08, 20/.1), hsl[30:+0.1, 330:+0.08], con +0.06 | 1월 1일 해돋이, 분홍·주황 하늘 | (근거 미확인, 국내 새해 행사 판단) |
| 11 | season_wintersea | 겨울 바다 | wb(−0.1, −0.01), sat −0.18, split(195/.08, 40/.02), con +0.06 | 겨울 바닷가, 회청록 | 팬톤 2027 청록 방향 |
| 12 | season_wintersun | 겨울 햇살 | wb(+0.04, 0), split(215/.07, 40/.07), hi −0.1, con +0.05 | 낮은 겨울 해, 따뜻한 빛·파란 그림자 | HitPaw 웜/쿨 대비 |

### 밤 9 (피부 보호 중심, 2장 원칙)

| # | id (제안) | 이름 | 레시피 | 장면 | 근거 |
|---|---|---|---|---|---|
| 13 | night_led | 하얀 가로등 | wb(+0.03, +0.01), sh +0.08, con −0.02, sat −0.05, fade 0.02 / fx grain 4 | 흰 LED 대로변(4000~5000K) | 서울 가로등 기준 |
| 14 | night_clear | 맑은 밤 | wb(−0.12, +0.03), hsl[30:−0.15], sh +0.06, con +0.04 | 주황 가로등·나트륨등 아래 셀카 (주황 덜기) | UniquePhoto·StudyRaid |
| 15 | night_pocha | 포장마차 | wb(−0.04, 0), hi −0.15, hsl[10:−0.1, 40:+0.05], sh +0.06, fade 0.02 | 주황 천막·전구 아래, 따뜻함은 두고 빨간 날림만 덜기 | 판단 |
| 16 | night_window | 창밖 야경 | sh +0.12, hi −0.22, split(215/.07, 40/.04), con −0.02 | 어두운 방 + 창밖 도시 불빛 | 판단 |
| 17 | night_candle | 촛불 | wb(+0.06, 0), hsl[15:−0.1], fade 0.03, sh +0.08, hi −0.1 / fx bloom 15 | 생일·연말 케이크 촛불, 어두운 방 | 판단 |
| 18 | night_snow | 밤눈 | split(210/.1, 40/.07), sh +0.05, sat −0.06 / fx sparkle 22 snow, grain 5 — **겹침 주의: night_tungsten** | 눈 내리는 밤 가로등 아래 | o2u·HitPaw |
| 19 | night_store | 편의점 | wb(+0.03, +0.05)(초록 기 덜기), sh +0.06, con +0.03, sat −0.04 | 형광등 편의점·지하철역 | UniquePhoto 형광등=초록 |
| 20 | night_karaoke | 노래방 | hsl[270:−0.2, 300:−0.15], wb(+0.04, 0), sh +0.06, con +0.05 | 보라·파랑 조명 실내, 피부 퍼렇게 뜨는 것 막기 | 판단 |
| 21 | night_lastbus | 막차 | fade 0.035, sh +0.08, wb(−0.05, +0.01), sat −0.1, con −0.04 / fx grain 7 | 버스·지하철 창가, 어두운 실내 | 판단 |

### 데일리 9

| # | id (제안) | 이름 | 레시피 | 장면 | 근거 |
|---|---|---|---|---|---|
| 22 | daily_asis | 무보정 | hi −0.12, sh +0.06, vib +0.03 (아주 약하게) | "필터 안 쓴 듯" 일상 기록 | 셋로그(앞선 조사) |
| 23 | daily_aqua | 물빛 | split(190/.04, 180/.05), exp +0.05, sat −0.04 — **겹침 주의: mood_mint** | 맑은 날 셀카, 은은한 청록 | 팬톤 2027 |
| 24 | daily_classroom | 교실 | wb(+0.04, +0.04)(형광등 초록 덜기), exp +0.06, con −0.04, sh +0.05 | 교실·학원 형광등 셀카 | UniquePhoto |
| 25 | daily_mirror | 거울 셀카 | wb(+0.02, +0.01), hi −0.18, sh +0.05, sat −0.03 | 엘리베이터·화장실 거울 (플래시 없이) | 앞선 조사 거울 컷 |
| 26 | daily_window | 창가 | exp +0.08, con −0.06, wb(+0.03, 0), hi −0.12, fade 0.015 | 창가 자연광, 카페·집 | 판단 |
| 27 | daily_overcast | 흐린 날 맑게 | wb(+0.06, +0.01), vib +0.08, con +0.05, exp +0.05 | 흐린 겨울 낮, 칙칙함 덜기 (mood_rainy 는 반대로 차분하게) | 판단 |
| 28 | daily_commute | 등굣길 | wb(−0.04, 0), con +0.05, hi −0.08, sat −0.04 | 아침 찬 공기, 맑고 선명한 거리 | 판단 |
| 29 | daily_home | 집콕 | wb(−0.07, +0.01)(3000K 전구 노란 기 덜기), sh +0.05, con −0.03 | 집 노란 조명 아래 낮 셀카 | 서울 LED 저색온도 |
| 30 | daily_matte | 보송 | hi −0.16, con −0.04, sat −0.04, fade 0.015 | 번들거림 덜고 보송한 피부 느낌 | (근거 미확인, 판단) |

**나눔:** 계절 12 · 밤 9 · 데일리 9 = 30.

**만들 때 우선순위 (판단)**
1. 올해 안에 넣을 것: 첫눈 · 트리 불빛 · 해돋이 · 맑은 밤 · 하얀 가로등.
2. 상시: 편의점 · 교실 · 무보정 · 거울 셀카.
3. 근거가 약한 것(판단만 있는 것)은 실제 사진으로 비교한 뒤에 넣기.

## 5. 다음에 할 일 (제안)

- 30개를 `design/filters/*.yaml` 로 옮겨 굽고 `lut verify` 를 돌려. 기존 135개와 ΔE 거리를 재고, **겹침 주의** 4개를 먼저 봐.
- 밤 후보는 실제 밤 셀카로 확인해야 해. 조명별(흰 LED·주황등·형광등·네온) 최소 1장씩, 피부색 범위도 여럿 필요해.
- 경쟁 앱의 '새로' 표시와 시즌 칸은 실제 앱 화면을 녹화해서 확인해 (문서로는 못 찾음).

## 6. 못 찾은 것 (한데 모음)

- 한국 10~20대 겨울 필터 사용 통계, 해시태그 수
- SNOW·B612 시즌 필터 출시 날짜·목록, 필터 내려받기 구조(기술 문서)
- 어느 앱이든 '새로(NEW)' 표시 방식의 공식 설명
- Foodie '매달 신규 필터' 원문 (다른 나라 등록 정보 검색 요약으로만 봄)
- 메이투·뷰티플러스의 필터 갱신 주기
- 라이트룸 v12.0 릴리스 노트 원문 (403)
- 밤 셀카 피부 탁함을 잰 자료
- 핀터레스트 2027 색 팔레트
