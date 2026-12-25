# 한국 20대 여성이 올리는 사진의 느낌 조사 (2026-12-25)

오너 요청: "한국 여자 실시간 피드·인스타 사진으로 봐야 한다, 메타 API 두드려 봐". 실제로 두드려 본 답: `graph.facebook.com/ig_hashtag_search` → `(#200) Provide valid app ID`.
우리 결론: 공식 길로는 '한국 20대 여성'만 고를 수 없고, 남의 사진을 가져오는 것도 약관이 막는다 → 공개 기사·앱 순위·브랜드 자료로 본 느낌을 카메라 묶음(`ssot/cameras.yaml`)에 옮겼다.
제대로 하려면 = 크리에이터에게 직접 허락받은 사진을 견본·비교용으로 쓴다.

**결론**
- 해시태그 API로 "한국 20대 여성 피드"만 골라 볼 수는 없어.
- 지금 6종에는 **올드폰(구형 아이폰)** 과 **뽀용(우윳빛 블러)** 이 빠져 있어. 내가 본 자료에선 이 둘의 근거가 가장 뚜렷했어.

## 1. 공식 API

**해시태그 검색**
- 비즈니스·크리에이터 계정, `instagram_basic`, Instagram Public Content Access, 앱 심사가 필요해. 한도는 [7일에 해시태그 30개](https://developers.facebook.com/docs/instagram-platform/instagram-api-with-facebook-login/hashtag-search).
- 이 기능은 ["only available with business verification"](https://developers.facebook.com/docs/features-reference/instagram-public-content-access)이야. 허용 용도는 해시태그 캠페인, 브랜드 여론, 응모자 확인 등이고, 필터 색 참고는 없어.
- [recent_media](https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-hashtag/recent-media)는 24시간 안의 글만, 한 쪽에 50개씩 줘. 오는 값은 캡션, media_url(앨범 제외), 링크, 시각, 좋아요·댓글 수야.
- username은 요청할 수 없고, 나이·국가 필터는 문서에 없어. 미성년자 사진이 섞여도 못 걸러.
- [top_media](https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-hashtag/top-media)는 2027-02-16부터 최대 200개야.

**약관**
- [플랫폼 약관](https://developers.facebook.com/terms/dfc_platform_terms/)은 데이터 판매와 허용 외 목적의 처리를 금지하고, 필요 없어지면 지우라고 해.
- [개발자 정책 6.2](https://developers.facebook.com/devpolicy/)는 사전 허락 없는 단순 표시·가져오기·백업을 금지해.
- 색 분석을 콕 집어 허용한 문구는 못 찾았어(미확인).
- 자동 수집은 ["express written permission"](https://www.facebook.com/legal/automated_data_collection_terms) 없이는 금지야.

**다른 공식 길**
- [Business Discovery](https://developers.facebook.com/docs/instagram-platform/instagram-api-with-facebook-login/business-discovery)는 남의 media_url을 안 줘.
- [oEmbed](https://developers.facebook.com/docs/instagram-platform/oembed)는 화면 표시용이고, 분석용 추출은 금지야.
- [Meta Content Library](https://transparency.meta.com/researchtools/meta-content-library/)는 연구가 핵심인 비영리 기관 소속만 신청할 수 있어.

**개인 개발자의 가장 짧은 길**
1. 크리에이터 10~20명에게 직접 연락해 원본과 서면 동의(분석·보관·앱 표시 범위)를 받아. 성인만. API가 필요 없어.
2. 내 계정 사진은 [Standard Access](https://developers.facebook.com/docs/instagram-platform/overview)로 읽어.
3. 그래도 해시태그가 필요하면 Meta 앱 → 페이지 연결 → 사업자 인증 → 화면 녹화로 심사. 이 용도로는 통과가 불투명해. 한국 개인사업자의 인증 서류는 미확인.

## 2·3. 실제로 쓰이는 룩과 필요한 조정

- L은 밝기(0~100), C는 색 진하기야. 1~3장씩 잰 대략값이라 유행 통계가 아니야.
- 기사 사진은 거의 아이돌, 앱 사진은 홍보용이야. 일반인 피드는 확인 못 했어.

| 룩 (근거·날짜) | 글에 나온 설명 | 직접 본 모습 | 앱 조정 |
|---|---|---|---|
| **올드폰** ([일요신문](https://www.ilyo.co.kr/?ac=article_view&entry_id=511809) 7/10, [GIKA](https://apps.apple.com/kr/app/id6755822636)·[The Tens](https://apps.apple.com/kr/app/id6770266422) 12월판) | 6S 중고 등록 +519%(2025년). SE "물 빠진 차가운", 7 "과노출 핑키쉬" | L 41~53, 검정 깊음, 하늘 하얗게 날아감, C 7~12 | 차가움/핑크 2색, 소프트, 잔노이즈, HDR 없음, 3:4 |
| **디카** ([코스모](https://www.cosmopolitan.co.kr/article/1895624) 1/20, [에스콰이어](https://www.esquirekorea.co.kr/article/1895238) 1/18) | "살짝 흐릿하고 날것" | 피부 희고 배경 회색, C 4~13, 노란 날짜 | 약한 플래시, 흐림, 날짜, 4:5 |
| **거울 플래시** (위 두 기사) | 거울 앞에서 플래시 | 흰 광원, 빛줄기, 초록 점, 검정 약간 뜸 | 광원 번짐, 빛줄기, 페이드 약간 |
| **밤 직광** ([Melune](https://apps.apple.com/kr/app/id6818167631) 12월판) | "얼굴은 밝게, 배경은 어둡게" | 가운데가 주변보다 L 15~32 밝음, 검정 1~3 | 중앙 플래시, 배경 어둡게, 대비 |
| **뽀용** ([베리필름](https://apps.apple.com/kr/app/id6741474933) 12월판) | "물먹은 듯 몽글뽀용" | L 75, C 9, 우윳빛 흰색, 핑크 볼 | 소프트 블러, 하이라이트 번짐, 핑크/쿨, 그레인 없음 |
| **저채도 분할** (코스모·에스콰이어 1월) | "채도를 낮춰 뽀얀 색감" 뒤 분할 | 위아래 2컷, C 4~5, 얼굴 일부 확대 | 2분할, 채도 낮춤 |
| **반짝이·스티커** (코스모 1/20) | 얼굴 주변 흰 반짝이 | 작은 별빛, 픽셀 리본, 이모지 | 별빛, 스티커 |
| **0.5배 광각** ([코스모](https://www.cosmopolitan.co.kr/article/1893648) 2025-12-16) | 접시를 렌즈 앞으로, 높이 들고 찍기 | 음식·손 크게, 얼굴 작게, C 10~26, 보정 거의 없음 | 필터보다 0.5배 촬영 안내, 3:4 |
| **셋로그** ([아시아경제](https://v.daum.net/v/20260625110202630) 6/25, [앱](https://apps.apple.com/kr/app/id6587576438)) | 5월 778만 명 추정, 필터·보정 없음 | 가로 컷 쌓기, 굵은 흰 시각 + 짧은 한글 | 무보정, 시각·한마디, 가로 컷 |
| **캠코더 캡처** (Melune 12월판) | "차갑고 차분한 색, 살짝 들뜬 검정" | L 57, 푸른 기, STBY·배터리 표시 | 쿨톤, 페이드, 화면 표시 |

- 캠코더는 앱 근거뿐이라 약해.
- '2016 감성'(노출↑, 대비↓, 페이드↑, 핑크)은 [개인 블로그](https://www.kang2oon.com/entry/2016-tumblr-aesthetic-trend) 근거라 참고만 해.
- 뒷모습·발·테이블 구도가 얼마나 흔한지, 크리에이터가 공개한 보정 수치, 인스타 공식 한국 리포트는 못 찾았어.
- [Pinterest Predicts 2027](https://www.webwire.com/ViewPressRel.asp?aId=365355)은 검색 요약만 봤고, 한국 사진 항목은 안 보였어.

## 4. 6종 계획 수정안 (내 판단)

| 지금 | 바꿀 것 |
|---|---|
| 일회용 | **밤 플래시**로. 중앙 플래시와 어두운 배경이 핵심. 내가 본 피드 사진엔 빛샘이 한 장도 없었으니 기본 끔 |
| 디카 | **과한 선명함 삭제**. 살짝 흐리게, 하이라이트 날림, 색 노이즈, 회색빛 배경. 날짜는 노랑·주황 |
| 즉석 사진 | 유지하되 우선순위 낮춤. 번짐은 약하게 |
| 필름 띠 | **올드폰**으로 교체(SE 차가움 / 7 핑크). 스프로킷 대신 2분할 프레임 |
| 흑백 사진관 | 카메라에서 빼고 필터로. 앱엔 흑백이 있지만 피드 유행 근거는 못 찾음. 그레인은 약하게 |
| 새벽 빛 | **뽀용**으로. 라일락 빛샘 삭제, 우윳빛 + 소프트 블러 + 핑크/쿨 |

- 빈 한 자리는 **셋로그식 시각 스탬프**(무보정 + 시각 + 한마디)를 추천해. 캠코더는 그다음.
- 공통: 기본 비율은 3:4와 4:5, 플래시·날짜·블러는 따로 켜고 끄게.
- 첫 제작 순서: 올드폰 → 디카 → 밤 플래시 → 뽀용.

**조사 과정에서 알릴 것**
- 얼루어 기사 하나는 읽은 뒤에야 그 사이트가 자동 읽기를 막는 걸 알았어. 그래서 근거에서 뺐고, 이후 보그·W도 안 봤어.
- 인스타그램에는 robots.txt만 요청했고 게시물은 수집 안 했어.
- 내려받은 사진은 전부 지웠어.
- Meta 문서는 요약 도구로 읽었으니, 심사를 넣기 전에 원문을 직접 확인해야 해.
