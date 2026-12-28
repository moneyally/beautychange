# 가격·크레딧 근거 (2026-12-20)

원본 값은 `ssot/entitlements.yaml` 의 `suggested_krw`. 스토어 콘솔이 실제 가격의 원본이고 앱은 스토어가 준 문자열만 보여준다.
**확정 (2026-12-20, 오너 '적정 금액 진행')**: 주 3,300 · 월 9,900 · 연 39,000(3일 무료) · 평생 99,000(원격 설정으로만) ·
크레딧 10개 3,300 / 50개 11,000 · AI 프로필 팩 6,600. 스토어 콘솔에 이 금액을 넣는다.
**바뀜 (2026-12-27, ADR 0076)**: 화면 이름은 '그림 N장'. 10장 묶음 2,900 · 50장 11,000. PRO 포함은 월간·연간 매달 25장, 주간 매주 6장.
근거: 실제 호출 2번에서 그림 한 장 ≈ $0.025 ≈ 34원, 말로만 답 ≈ 1원 (ADR 0075 보탬 3). 10장 묶음 받는 돈 ≈ 2,465원 − 원가 340원.
**바뀜 (2026-12-28, ADR 0077)**: 구독제로. 무료(처음 2장·하루 대화 10번) · PRO(위 가격 그대로, 매달 25장·하루 50번) · **PRO+ 월 19,900 · 연 149,000**(매달 80장·하루 150번). **그림 묶음은 팔지 않는다** (위 10장·50장 값은 옛 기록). 기준·원가 비율은 `docs/design/SUBSCRIPTION_PLANS.md`.

## 한국 App Store 경쟁 앱 '앱 내 구입' (2026-12-20 apps.apple.com/kr 에서 직접 읽음)

같은 앱에 연간 상품이 여러 개면 정가·할인가가 섞여 있는 것이다.

| 앱 | 주간 | 월간 | 연간 | 크레딧·팩 |
|---|---|---|---|---|
| 스노우 (SNOW) | – | 11,900 | 46,000 / 39,000 | 300 = 3,000 · 660 = 6,600 |
| B612 (SNOW) | – | 11,900 | 46,000 / 36,000 | 300 = 3,000 · 790 = 7,900 · 1,040 = 9,900 |
| 에픽 (SNOW) | 3,300 | 10,900 | 39,900 / 할인 30,000 | – |
| 메이투 | 9,900 | 11,900 | 48,000 · 33,900~43,000 | VIP+ 19,900 |
| 뷰티플러스 | – | 9,900 | 41,500~69,000 | – |
| 픽스아트 | 4,100 | Pro 5,900~12,900 | Pro 39,000 · Gold 61,900 | – |
| 페이스튠 | – | 7,000~17,000 | 44,000~99,000 | – |
| 유라이크 | – | 4,500~4,900 | 28,000~54,000 (3일 무료) | – |
| 렌사 | 3,900 | 6,000 | 37,000~40,000 | 아바타 팩 3,300~9,900 |

출처: https://apps.apple.com/kr/app/id1022267439 · id904209370 · id1577705074 · id416048305 · id622434129 · id587366035 · id1149994032 · id1398796436 · id1436732536

## 뷰티체인지 제안 (원)

| 상품 | 예전 | 제안 | 이유 |
|---|---|---|---|
| 주간 | 4,400 | **3,300** | 에픽·렌사와 같은 줄. 주간은 '연간이 싸 보이게' 하는 자리 |
| 월간 | 8,900 | **9,900** | 스노우·메이투(11,900)보다 아래, 뷰티플러스와 같음 |
| 연간 (3일 무료) | 44,000 | **39,000** | 에픽·픽스아트 정가와 같음. 월 3,250원꼴 → 월간의 1/3 |
| 평생 | 119,000 | **99,000** | 페이스튠 평생(99,000)과 같음. 원격 설정으로만 연다 |
| 크레딧 10 | 2,200 | **3,300** | 경쟁 앱 가장 작은 팩이 1,500~3,300 |
| 크레딧 50 | 8,800 | **11,000** | 한 번에 220원꼴, 10개보다 33% 쌈 |
| AI 프로필 팩 | 6,600 | 6,600 (그대로) | 렌사 아바타 팩과 같은 줄 |

- 한국 앱들은 페이지에 체험 문구가 거의 없다(유라이크만 3일). 우리는 연간 3일 무료를 두되, **체험 문구는 스토어가 그 사용자에게 체험을 준 경우에만** 보인다 (S2-1).
- PRO 기간 크레딧은 2026-12-23 부터 서버가 실제로 준다 (ADR 0030) → 결제 화면에 고른 이용권의 수를 적는다.

## 남는 돈 계산 (스토어 수수료 15% 기준)

Apple 소규모 사업자 프로그램·Google Play 구독은 수수료 15%. 매출이 커져 30% 가 되면 아래 값의 82% 정도다.

| 상품 | 결제 | 받는 돈 | 비고 |
|---|---|---|---|
| 월간 | 9,900 | 8,415 | |
| 연간 | 39,000 | 33,150 | 한 달 2,760 |
| 크레딧 1개 (10개 팩) | 330 | 280 | AI 한 번 원가 15~60원 → 남음 |
| 크레딧 1개 (50개 팩) | 220 | 187 | 원가가 높은 AI(2크레딧)도 남음 |

AI 원가: 호스팅 이미지 모델 한 장 $0.01~0.04 (fal·Replicate 공개 가격, 2026). 우리 GPU 로 옮기면 더 낮아진다.

## 업계 자료 (RevenueCat State of Subscription Apps 2026)

- 사진·영상 앱은 **주간 결제 비율이 33% 로 모든 분야 중 가장 높다.**
- 대신 재결제율이 낮다: 연간 23%, 월간 48%, 주간 45%. → 연간 첫 결제가 중요하다. 연간을 기본 선택 + 3일 무료로 둔 이유.
- 출처: https://www.revenuecat.com/state-of-subscription-apps · https://www.revenuecat.com/blog/growth/average-subscription-renewal-rates-by-app-category

## PRO 매달 그림 (ADR 0030 → 0076)

- 월간·연간 **매달 25장**, 주간 **매주 6장** (그 기간 안에 쓰기, 이월 없음). 원가 약 850원 → 연간 한 달 몫 2,760원 안.
- 결제 화면 혜택 줄은 원격 설정 값을 그대로 쓴다.

## 결제·환불 바로가기

| 할 일 | iOS | Android |
|---|---|---|
| 구독 관리·해지 | RevenueCat `managementURL` → 없으면 `apps.apple.com/account/subscriptions` | `managementURL`(sku·package 붙은 Play 구독 화면) → 없으면 `play.google.com/store/account/subscriptions` |
| 환불 | 앱 안 환불 창 (StoreKit `beginRefundRequest`, iOS 15+, RevenueCat `beginRefundRequestForActiveEntitlement`) → 실패하면 `reportaproblem.apple.com` | 앱 안 환불 API 없음 → Play 주문 내역 `play.google.com/store/account/orderhistory` (결제 후 48시간 안이면 바로 요청 가능) |

출처:
- https://developer.android.com/google/play/billing/subs (구독 화면 딥링크 sku·package)
- https://support.google.com/googleplay/answer/2479637 (Play 환불, 48시간)
- https://developer.apple.com/documentation/storekit/transaction/beginrefundrequest(in:)-9k0pj
- https://pub.dev/documentation/purchases_flutter/latest/purchases_flutter/Purchases/beginRefundRequestForActiveEntitlement.html
- https://revenuecat.github.io/codelabs/guides/check-intro-eligibility.html (체험 자격: iOS 전용 조회, Android 는 상품 옵션)
