# 0025. 크레딧 구매·환불과 PRO 상태는 RevenueCat 웹훅으로 서버 원장에

- 상태: 채택 (2026-12-22)

## 맥락

크레딧(AI 템플릿)은 서버 원장(`credit_ledger`, ADR 0009)에서 뺀다. 사는 것은 스토어(App Store·Google Play) →
RevenueCat 이다. 앱이 '샀어요'라고 서버에 말하게 하면 위조할 수 있으므로, 돈이 오간 사실은 RevenueCat 이 서버로 직접
알려 줘야 한다. 확인한 규칙 (RevenueCat 문서 integrations/webhooks · event-types-and-fields, 2026-12-22):

- 본문 `{"api_version": "1.0", "event": {...}}`. 새 칸·새 이벤트 종류가 예고 없이 생길 수 있다.
- 인증: 대시보드에 적은 Authorization 헤더 값을 매번 보낸다. 선택으로 HMAC 서명
  `X-RevenueCat-Webhook-Signature: t=<초>,v1=<hex>` = HMAC-SHA256(비밀, "<t>.<본문 원문>"), 시각은 5분쯤까지 허용 권장.
- 200 만 성공. 60초 안에 답해야 하고, 실패면 같은 `event.id` 로 5번까지(약 80분) 다시 보낸다. 드물게 중복도 온다 → `id` 로 한 번만.
- 소모품·평생 = `NON_RENEWING_PURCHASE`. 환불 = `CANCELLATION` + `cancel_reason: CUSTOMER_SUPPORT`. App Store 환불 취소 = `REFUND_REVERSED`.
  구독 = `INITIAL_PURCHASE`·`RENEWAL`·`EXPIRATION`·`BILLING_ISSUE`·`SUBSCRIPTION_PAUSED`… `TEST` = 대시보드 시험.
- 사용자: `app_user_id`(마지막)·`original_app_user_id`·`aliases`. `TRANSFER` 는 `transferred_to` 쪽.
- `environment` = `SANDBOX`/`PRODUCTION`. Play 구독 `product_id` 는 '상품:기본 요금제' 모양.

## 결정

- 경로 `POST /v1/webhooks/revenuecat`. `BC_REVENUECAT_AUTH`(16자 이상)가 없으면 404 (닫힘). `BC_REVENUECAT_HMAC` 가 있으면 서명도 필수, 5분 넘은 서명 거절.
  인증 값은 sha256 끼리 비교 (원문을 들고 다니지 않음).
- 이벤트를 `revenuecat_events`(id = event.id)에 **먼저** 넣고, 이미 있으면 아무것도 안 한다. 처리와 같은 트랜잭션이라 처리 중 실패하면 표에도 안 남고 RevenueCat 이 다시 보낸다.
- 상품표는 SSOT 하나: `ssot/entitlements.yaml` → `bc_tool gen` → `server/crates/bc_api/src/products.g.json`
  (App Store id, Play 상품 id, Play 구독은 '상품:요금제'만 — 요금제끼리 상품 id 가 같아서).
- 크레딧: 산 만큼(× `quantity`) 넣고 환불이면 뺀다. 원장 키는 **거래 번호**(`rc:buy:<transaction_id>`, `rc:refund:…`, `rc:refund_rev:…`) →
  다른 event id 로 같은 거래가 와도 한 번만. 환불 때 이미 썼으면 잔액이 0 아래로 내려가고 다음 충전에서 메운다 (환불 악용 방지).
  환불이 아닌 취소(`UNKNOWN` 등)는 크레딧을 건드리지 않는다.
- PRO: `entitlements` 표에 상태만(active·grace·expired·refunded·paused). 상태를 정한 이벤트 시각(`event_at`)보다 이른 이벤트가 늦게 와도 덮지 않는다.
  자동 갱신만 끈 해지는 바꾸지 않는다(기간 끝에 `EXPIRATION`). 앱은 지금처럼 RevenueCat SDK 로 PRO 를 판단하고, 이 표는 서버 쪽 판단용.
- 샌드박스 이벤트는 `BC_REVENUECAT_SANDBOX=1` 인 서버(시험 서버)만 반영. 운영 서버는 표에 `sandbox` 로만 남긴다.
- 줄 곳을 모르는 이벤트(우리 사용자가 아님 `no_user`, 상품표에 없음 `unknown_product`)도 200 으로 받고 표·로그에 남긴다 —
  다시 보내 봐야 바뀌지 않으니. 운영자가 표를 보고 손으로 처리한다.
- 앱은 RevenueCat 에 **우리 사용자 id(uuid)로 로그인**해야 웹훅이 사용자를 찾는다: 크레딧을 사기 직전 `GET /v1/me` 의 `user_id` 로
  `Purchases.logIn` (purchases_flutter 12.5). 못 묶으면 팔지 않는다 — 돈은 나가고 크레딧은 줄 곳을 모르게 되니까.
  결제 뒤 앱은 크레딧을 만들지 않고, 잔액을 몇 번 다시 읽어 늘었을 때만 '들어왔어요'.

## 결과

- 돈이 오간 사실만 크레딧이 된다 (앱이 크레딧을 만들 수 없음). 재시도·중복·늦은 도착에 안전.
- 운영: RevenueCat 대시보드에 웹훅 주소·Authorization 값(·HMAC)을 넣고 서버 `.env` 에 같은 값을 넣는다 — **오너 할 일**.
- 남은 것: 실제 스토어 시험 구매(샌드박스)로 이벤트 모양·지연 확인 (미확인). PRO 구독도 같은 id 로 묶으려면 앱 시작 때 logIn (지금은 크레딧 살 때만).
