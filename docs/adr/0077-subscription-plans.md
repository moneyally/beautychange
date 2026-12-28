# 0077. 구독제: 무료 · PRO · PRO+ 플랜마다 그림·대화 한도, 그림 묶음은 팔지 않는다 (2026-12-28)

- 상태: 채택 (오너 2026-12-28 "말로 하는 것도 토큰이 나가니까 문서랑 코드 다 바꿔서 구독제로. 기준을 세워서 각 구독 플랜별로",
  고른 것: 플랜 "무료+PRO+PRO플러스", 묶음 "없앰"). 설계 `docs/design/SUBSCRIPTION_PLANS.md`.
- 바꾸는 것: ADR 0076 의 '말은 세지 않는다'·'다 쓰면 묶음으로'·묶음 가격, ADR 0075 의 소담 하루 횟수(`agent.daily` 40, 모두 같음).
  그대로: 크레딧 원장 하나(ADR 0009), 기간 몫부터 쓰는 순서(ADR 0030), 0장이면 말로만 돕기(ADR 0076), 하루 달러 상한(SSOT `costs`).
- 코드: 서버 `plans.rs`(`Tier`·`tier`·`chat_limit`·`chat_used`), `ai/mod.rs agent_room`, `account::me_json`(`plan`·`chat_today`),
  `pro_credits::plan_spec`(PRO+ 두 상품), `revenuecat.rs`(소모품 지급 길 지움) / 앱 `ai_api.dart`(`AiTier`·`AiWallet.tier/chatUsed/chatLimit`),
  `credit_shop.dart`(`openUpgrade`·`upgradeLabel`·판), `ai_thread_view.dart`(`_OutOfPictures`·`_DailyLimit`), `paywall_page.dart`(PRO / PRO+ 칸).
  시험 서버 `tests/agent.rs`·`tests/revenuecat.rs`·`tests/pro_credits.rs`, 앱 `test/ai_pictures_test.dart`·`test/paywall_test.dart`.

## 맥락

실제 호출 2번(ADR 0075 보탬 3): 그림 한 장 ≈ 34원, 말로만 답 ≈ 1원. 말은 싸지만 공짜가 아니고, 묶음을 팔면
'다 떨어지면 또 사세요'가 되어 결제 화면이 두 갈래가 된다. 구독 하나로 모으고, 많이 쓰는 사람은 위 플랜으로 보낸다.

## 결정

| 플랜 | 결제 (권장가, 스토어 콘솔이 원본) | 그림 | 소담과 대화 (최근 24시간) |
|---|---|---|---|
| 무료 | 0 | 처음 한 번 2장 | 10번 |
| PRO | 주 3,300 · 월 9,900 · 연 39,000 · 평생 99,000 | 매달 25장 (주간 매주 6장, 평생 없음) | 50번 |
| PRO+ | 월 19,900 · 연 149,000 | 매달 80장 | 150번 |

- **기준**: 한 달 내내 한도를 다 써도 원가가 받는 돈(결제 − 수수료 15%)을 넘지 않는다. PRO 연간은 다 쓰면 약 85% 라 남는 게 거의 없다 —
  쓰는 양을 보고 연간 대화 한도를 낮출지 오너가 정한다(원격 설정 하나).
- **이용 권한은 `pro` 하나 그대로.** PRO+ 도 PRO 도구 전부. 등급은 이용 권한의 상품 id 로만 정한다 — SSOT 상품에 `tier: plus`.
  스토어: App Store 는 같은 구독 그룹 안에 PRO+ 를 높은 단계로(올리면 바로, 내리면 다음 갱신부터 — 스토어 규칙),
  Play 는 구독 상품 `pro` 하나에 기본 요금제 `plus-monthly`·`plus-yearly`.
  출처: [App Store Connect 구독 정보](https://developer.apple.com/help/app-store-connect/reference/auto-renewable-subscription-information),
  [Apple 구독](https://developer.apple.com/app-store/subscriptions/).
- **숫자는 전부 원격 설정**: `credits_monthly`·`credits_yearly_per_month`·`credits_weekly`·`credits_plus_monthly`,
  `chat_daily_free`·`chat_daily_pro`·`chat_daily_plus`. 서버는 SSOT 기본값 → 운영자 값(0~1000 으로 자름)을 읽는다.
- **말 한 번 = 소담에게 보낸 작업 하나** (그림을 그린 말도 한 번). 서버 전체 하루 상한(`AGENT_SERVER_DAILY`)은 그 앞에서 그대로.
- **소담이 되물은 카드에 답한 말은 안 센다** (오너 2026-12-28, 소담은 원하는 스타일을 자주 묻는다). 앱이 `answer` 라고만 해서는 안 되고,
  서버가 그 사람의 앞 작업(`context`) 중 실제로 카드를 띄웠고 하루 안이며 아직 아무도 답하지 않은 작업을 찾아야 한다(`plans::open_ask`),
  찾으면 새 작업 `payload.answers` 에 그 id 를 적는다. 같은 물음에 동시에 두 번 답하면 사용자 줄 잠금 뒤 다시 보고 늦은 쪽은 센다(`plans::answered`).
  답한 말은 다시 묻지 않으니(`can_ask`) 공짜 답은 센 말 하나에 많아야 하나 — 원가는 많아야 두 배(말 한 번 ≈ 1원), 하루 달러 상한은 그대로.
  한도를 다 쓴 뒤에 온 카드에도 답할 수 있다.
- **묶음(`credits_10`·`credits_50`)은 상품표에서 지운다.** 웹훅의 소모품 지급 길도 지운다 — 아직 출시 전이라 산 사람이 없다.
  원장에 이미 있는 줄은 그대로 남는다.
- **화면**: 알약 → 판에 구독 몫·받은 그림·**오늘 소담과 대화 `n / 한도`**·한 칸 위 플랜 단추(PRO+ 면 없음).
  그림이 다 떨어지면 답 아래 카드에 다시 채워지는 날 + 위 플랜. 대화를 다 쓰면 '만들지 못했어요' 없이 카드 하나('하루가 지나면 다시 채워져요' +
  위 플랜, 마지막 말에만). 결제 화면은 PRO / PRO+ 칸을 위에서 고르고, 혜택 줄에 그 플랜의 그림·대화 수. 결제창을 저절로 띄우지 않는다.
- **`GET /v1/me`** 에 `plan`(free·pro·plus)·`chat_today {used, limit}`. 앱은 보여 주기만 하고 계산하지 않는다.
- 약관 제7조(등급·등급 변경은 앱마켓 정책), 제10조 3항(무상 지급 크레딧)·7항(대화 횟수), 제11조(구매 크레딧 문구 지움), 방침 제2조 표.

## 결과

- 많이 쓰는 사람의 돈이 위 플랜으로 모인다. 무료 사용자는 말로는 하루 10번까지 도움을 받는다.
- 한도 숫자가 틀렸으면 앱 배포 없이 원격 설정으로 바꾼다. 실제 쓰는 양은 `ai_usage` 표 · `GET /v1/admin/ai/usage`.
- 남은 일: 스토어 콘솔에 PRO+ 상품·구독 그룹 단계·Play 기본 요금제 넣기(오너), RevenueCat 오퍼링에 PRO+ 패키지.
