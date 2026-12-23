# 필름·아날로그·아이폰 필름 느낌 유행 조사 (2026-12-23, 에이전트 웹 조사)

오너 요청 "필름도 아이폰 필름 느낌도 같이, 여러 개, 요즘 트렌드". 근거는 기사·리뷰·제조사 문서. 표의 '구현' 숫자는 제안 값(실제 스캔과 대조 전).
필름·앱 이름은 상표 — 화면에는 일반 이름만 (CLAUDE.md 4장).

## 0. 결론

- 한국에서 지금 가장 뜨거운 건 **2000년대 디카(CCD) 감성**: 번개장터 디카 거래 +35.5%(2026-01, 20대 여성 22.6% 최다) — [헤럴드경제](https://www.heraldk.com/article/2026051418300062697),
  에이블리 디카 판매 +74%(2026-01~09, 구매자 63% 20세 이하)·지그재그 +184% — [세계일보](https://www.segye.com/newsView/20261008504042). 해외도 같음 [NPR 2026-07](https://www.npr.org/2026/07/18/nx-s1-5896117/retro-digital-camera-analog-reboot), 옛 아이폰(4·5c) 유행 [DIYP](https://www.diyphotography.net/gen-zs-latest-photo-craze-is-the-vintage-iphone-4-what-can-we-learn-from-them/)·[BGR](https://www.bgr.com/2315607/iphone-5c-searches-gen-z-retro-camera/?zsource=aol).
- 필름은 따뜻한 소비자 필름(골드 계열)·인물용 크리미(포트라 계열)가 기본, 밤은 텅스텐(800T 계열) 빨간 번짐 [PetaPixel 2026-09](https://petapixel.com/2026/09/11/a-glowing-endorsement-of-cinestills-super-popular-800t-film/).
- 아이폰: iOS 27 사진 스타일에 질감(피부 부드럽게·필름 그레인) 조절 [Apple 지원](https://support.apple.com/en-is/guide/iphone/iph629d2cd37/ios)·[MacRumors](https://www.macrumors.com/2026/09/09/texture-and-grain-controls-photographic-styles/).
- 빠진 부품 상위 5: 정면 플래시 · 피부 따로 색 · 소프트 블룸(디퓨전) · 날짜 도장 · 테두리.

## 1. 느낌 순위

| # | 일반 이름 | 레시피 (출처 / 구현 제안) | 근거 |
|---|---|---|---|
| 1 | 2000년대 디카 | 출처: 가까운 정면 플래시, 중앙 과노출, 하이라이트 쉽게 날아감, 높은 채도, 따뜻한 피부, 실내 색 틀어짐, 약간 뭉갠 해상도, 주황 날짜. 구현: 0.3~0.5배 줄였다 키우기 + 약한 과샤픈 + 색 노이즈 + 하이라이트 롤오프 없음 + 채도 +15~25% + 플래시 + 날짜. 번짐·빛 샘 끔 | [헤럴드](https://www.heraldk.com/article/2026051418300062697) [세계](https://www.segye.com/newsView/20261008504042) [Canon](https://www.canon-europe.com/view/genz-digicams/) [Adorama](https://www.adorama.com/alc/photographers-reviving-vintage-ccd-digicams/) |
| 2 | 플래시 스냅 (Y2K) | 피사체 하얗게, 배경 급히 어둡게, 강한 대비. 구현: 얼굴·가운데 밝게 + 거리 따라 감소 + 피부 반사광, 선택: 셔터 끌림 | [Back Market](https://backmarket.com/en-us/c/photo-and-video/digicam-trend-nostalgia-social-media) [Parabo](https://blog.parabo.press/blog/disposable-camera-phone-photos/) |
| 3 | 옛 폰 카메라 | 거친 대비·노이즈·좁은 계조. 구현: 4:3, 낮은 해상도, 과샤픈, 하이라이트 잘림, 그림자 노이즈, 살짝 차갑거나 녹색 | [DCW](https://digitalcameraworld.com/news/bloody-hell-now-gen-zers-are-taking-photos-on-old-4mp-iphones) [BGR](https://www.bgr.com/2315607/iphone-5c-searches-gen-z-retro-camera/?zsource=aol) [SCMP](https://www.scmp.com/lifestyle/gadgets/article/3298649/gen-z-go-retro-using-1st-gen-iphone-se-iphone-6s-and-5s-digital-cameras-take-photos) |
| 4 | 일회용 | 블로그 값: 검정 30·흰 230, RGB ×1.2/1.05/0.85, 흐림 1px, 대비 1.2, 그레인 σ10, 모서리 50% 비네트, 약한 플래시 ~2m. 구현: film_disposable + 플래시 감소 + 날짜 + 주변 흐림 | [pjrigali](https://pjrigali.github.io/photo/disposable-camera) [세계](https://www.segye.com/newsView/20261008504042) |
| 5 | 따뜻한 소비자 필름 | 노랑·빨강 따뜻, 중간 대비, 하이라이트 약함, 피부 노래질 수 있음, 중간 그레인. 구현: 검정 +8~12, 하이라이트 살짝 누름, 중간 노랑·주황, 그림자 약한 녹황, 채도 +10% | [UniquePhoto](https://www.uniquephoto.com/photoinsider/film-stock-comparisons-color-rendition-grain-and-compatibility) [Emulsive](https://emulsive.org/featured/film-review-kodak-gold-200-vs-fujicolor-c200-comparison-by-dan-marinelli) |
| 6 | 인물용 크리미 필름 | 절제된 색, 낮은 대비, 부드러운 롤오프, 고운 그레인, 피부 중립~따뜻. 구현: 검정 살짝 + 긴 어깨, 채도 −5~−10%, 피부만 복숭아, 고운 그레인. 뷰티 기본 필름 | [UniquePhoto](https://www.uniquephoto.com/photoinsider/film-stock-comparisons-color-rendition-grain-and-compatibility) [Fstoppers](https://fstoppers.com/film/archenemies-kodak-portra-400-versus-fuji-pro-400h-507223) |
| 7 | 파스텔 시원한 필름 | 파스텔, 덜 진하고 덜 대비, 녹색 짙음, 피부 시원. 구현: 검정 크게 올림, +0.3EV, 하이라이트 민트·시안, 녹색→청록, 채도 −15% | [Wikipedia](https://www.wikipedia.org/wiki/Fujicolor_Pro) |
| 8 | 시원한 일상 필름 | 시원, 녹·파 강조, 그림자 녹색, 하이라이트 붉은 기 | [Dehancer](https://www.dehancer.com/learn/articles/kodak-color-plus-200-fujicolor-c200) |
| 9 | 텅스텐 밤 필름 | 낮엔 파랗게, 밝은 빛 둘레 빨간 번짐(RGB 1.2/0.03/0.03, 색 처리 전), 뚜렷한 그레인 | [PetaPixel](https://petapixel.com/2026/09/11/a-glowing-endorsement-of-cinestills-super-popular-800t-film/) [Codrops Latent](https://tympanus.net/codrops/discover/latent/) |
| 10 | 즉석 사진 | 쨍한 쪽(검정 붉고 흰색 날아감) / 몽환 쪽(파스텔, 그림자 시안, 크림 하이라이트) + 흰 테두리(아래 두껍게) | [Skylum](https://blog.skylum.com/polaroid-vs-instax/) |
| 11 | 유통기한 필름 | 우윳빛 그림자 안개, 낮은 대비, 그레인 ↑, 빨강·노랑·마젠타 쏠림 | [PetaPixel 2025-02](https://petapixel.com/2025/02/07/i-shot-20-year-expired-kodak-ultra-film-and-you-should-too) |
| 12 | 하프프레임 2컷 | 세로 두 장 + 얇은 검은 틈 (레이아웃) — 2025–26 판매 미확인 | [DCW](https://www.digitalcameraworld.com/features/the-history-of-the-half-frame-camera) |
| 13 | 쨍한 고채도 필름 | 고운 그레인, 아주 높은 채도, 피부 붉어짐 → 풍경·여행 | [PetaPixel](https://petapixel.com/2026/09/18/kodak-ektar-100-brings-fine-grain-and-vivid-color-saturation/) |
| 14 | 흑백 필름 | 낮거나 중간 대비, 굵은 그레인, 녹색 가중 변환 | [Emulsive](https://emulsive.org/reviews/ilford-hp5-plus-in-35mm-120-and-sheet-formats) |
| 15 | 보라 반전 | 녹색→보라, 강한 비네트 — 이 연령대 인기 미확인 | [Richard Haw](https://richardhaw.com/2022/12/03/review-lomography-lomochrome-purple-100-400/) |

보조: 필름 번(유행 기사 미확인) · 날짜 도장(디카 기사에 반복) · 구멍 테두리(미확인).

## 2. 아이폰 필름 감성

- 사진 스타일: 피부 톤 계열(Cool Rose·Neutral·Amber·Gold·Rose Gold) + 분위기 계열(Vibrant·Natural·Luminous·Dramatic·Quiet·Cozy·Ethereal·흑백 2), iOS 26 Bright.
  2차원 패드(가로 색, 세로 밝기) + 강도 막대 [MacRumors](https://www.macrumors.com/guide/iphone-16-photographic-styles/).
- 원리: "사진의 부분마다 특정 색을 다르게" = **피부와 배경을 따로** [Apple 지원](https://support.apple.com/en-is/guide/iphone/iph629d2cd37/ios). 우리 LUT 는 화면 전체 같은 색이라 이게 가장 큰 차이.
- 필름 쪽으로 가까운 것: 바랜 연주황(Quiet 계열) · 따뜻(Amber·Gold) · 붉은 분홍(Rose Gold) · 연분홍 몽환(Luminous) · 옅은 파랑(Ethereal) · 진한 빨강 실내(Cozy)
  [Cult of Mac](https://www.cultofmac.com/how-to/iphone-photo-styles) [MakeTechEasier](https://maketecheasier.com/photographic-style-iphone/).
- 한국 사용자: 필름 카메라 흉내 앱(24장·현상 대기·98년 날짜·빨간 빛 줄), 국내 감성 필터 앱(그레인·빛·먼지, 크리에이터 이름 필터), 기본 편집(채도·대비 ↓ + 비네트 + 노이즈 + 따뜻하게).
  [필름화](https://apps.apple.com/KR/app/id6443723657) [LoFi Cam](https://apps.apple.com/kr/app/lofi-cam-%EB%A0%88%ED%8A%B8%EB%A1%9C-%EB%94%94%EC%A7%80%ED%84%B8-%ED%95%84%EB%A6%84-ccd-%EC%B9%B4%EB%A9%94%EB%9D%BC/id1604592450?l=ko) [VSCO 프리셋 재출시 2026-02](https://petapixel.com/2026/02/12/vsco-brings-back-beloved-film-inspired-lightroom-presets). 한국 앱 순위 수치 미확인.

## 3. 새 부품 (영향 큰 순)

1. 정면 플래시 (디카·일회용·Y2K·옛 폰) — 얼굴/가운데 +0.7~1.2EV, 거리 감소, 피부 반사광.
2. 피부 따로 색 (아이폰 원리) — 피부 마스크 안은 피부용 강도.
3. 소프트 블룸 — 밝은 곳만 뽑아 여러 크기 흐림, 블랙 보존 ([Dehancer](https://www.dehancer.com/learn/articles/bloom-how-it-works)).
4. 날짜 도장 — 주황 7세그먼트, 번짐, '98 형식, 촬영일.
5. 테두리 — 즉석 흰 테두리·하프프레임·스캔 검은 테두리 (상표 글자 금지).
6. 하이라이트 어깨·검정 올림 곡선 값.
7. 디카 묶음 — 줄였다 키우기·과샤픈·색 노이즈.
8. 그레인 개선 — 밝기별 세기·곱하기·채널별 ([glsl-film-grain MIT](https://github.com/mattdesl/glsl-film-grain)).
9. 번짐 색 값 (텅스텐 = 거의 빨강).
10. 그림자·하이라이트 따로 색.
11. 필름 번 띠 · 12. 색수차+주변 흐림 · 13. 스캔 흠집 · 14. 셔터 끌림.

## 4. 오픈소스 (라이선스)

- 쓸 수 있음: libaom AV1 그레인 합성 (BSD-2 + AOMedia 특허 1.0, 파일 확인) · mattdesl/glsl-film-grain (MIT, README 확인).
- 아이디어만: Newson 필름 그레인(IPOL, GPL-3) · spektrafilm(GPL3 추정, 미확인) · darktable(GPL) · Filmulator(GPLv3 추정) ·
  RawTherapee HaldCLUT(라이선스 미확인 → 쓰지 않음) · cyangraphics/clut(CC BY-SA → 피함) · Codrops Latent(라이선스 미확인) · Dehancer(상용) · G'MIC(CeCILL, 피함).

## 5. 미확인

한국 앱 순위·사용 비중, 2025–26 해시태그 수, 필름 번·구멍 테두리 유행 기사, 하프프레임 판매, iOS 27 질감 정확한 동작, 사진 스타일 수치(비공개), 일부 LICENSE 원문, 구현 숫자(실제 스캔 대조 전).
