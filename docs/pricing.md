# 가격·크레딧 근거 (2026-12-20)

원본 값은 `ssot/entitlements.yaml` 의 `suggested_krw`. 스토어 콘솔이 실제 가격의 원본이고 앱은 스토어가 준 문자열만 보여준다.
**최종 금액은 오너가 정한다.** 아래는 정할 때 보는 표다.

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
- PRO 에 '매달 크레딧 포함'은 서버가 실제로 주기 전까지 화면에 안 쓴다 (S5 에서 정함).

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
