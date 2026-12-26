//! RevenueCat 웹훅 (ADR 0025): 인증·서명, 크레딧 구매·환불은 한 번만, PRO 상태, 늦은 이벤트.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::{AppState, revenuecat::Settings, router};
use hmac::{Hmac, Mac};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sha2::Sha256;
use std::sync::Arc;
use tower::ServiceExt;
use uuid::Uuid;

const AUTH: &str = "Bearer rc-webhook-secret-0123456789";
const HMAC_SECRET: &str = "rc-hmac-secret";

struct Env {
    app: Router,
    db: sqlx::PgPool,
    user: Uuid,
}

async fn env_with(settings: Option<Settings>) -> Env {
    let db = common::fresh_db().await;
    let user: Uuid = sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(&db)
        .await
        .unwrap();
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: settings.map(Arc::new),
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    Env { app, db, user }
}

async fn env() -> Env {
    env_with(Some(Settings::new(AUTH, None, false))).await
}

fn event(user: Uuid, kind: &str, product: &str, txn: &str, id: &str) -> Value {
    json!({
        "api_version": "1.0",
        "event": {
            "id": id,
            "type": kind,
            "app_user_id": user.to_string(),
            "original_app_user_id": "$RCAnonymousID:abc",
            "aliases": ["$RCAnonymousID:abc", user.to_string()],
            "product_id": product,
            "transaction_id": txn,
            "original_transaction_id": txn,
            "environment": "PRODUCTION",
            "store": "PLAY_STORE",
            "event_timestamp_ms": 1_766_000_000_000_i64,
            "unknown_future_field": {"x": 1}
        }
    })
}

async fn post(env: &Env, body: &Value, headers: &[(&str, String)]) -> (u16, Value) {
    let mut req =
        Request::post("/v1/webhooks/revenuecat").header("content-type", "application/json");
    for (k, v) in headers {
        req = req.header(*k, v);
    }
    let res = env
        .app
        .clone()
        .oneshot(req.body(Body::from(body.to_string())).unwrap())
        .await
        .unwrap();
    let status = res.status().as_u16();
    let bytes = res.into_body().collect().await.unwrap().to_bytes();
    (
        status,
        serde_json::from_slice(&bytes).unwrap_or(Value::Null),
    )
}

async fn send(env: &Env, body: &Value) -> (u16, Value) {
    post(env, body, &[("authorization", AUTH.to_string())]).await
}

async fn balance(env: &Env) -> i64 {
    bc_api::credits::balance(&env.db, env.user).await.unwrap()
}

#[tokio::test]
async fn 크레딧을_사면_상품표만큼_넣고_같은_이벤트가_다시_와도_한_번만() {
    let e = env().await;
    let body = event(
        e.user,
        "NON_RENEWING_PURCHASE",
        "credits_10",
        "GPA.1",
        "ev-1",
    );
    let (s, v) = send(&e, &body).await;
    assert_eq!(s, 200);
    assert_eq!(v["outcome"], "granted");
    assert_eq!(balance(&e).await, 10);
    // RevenueCat 재시도 = 같은 event.id
    let (s, v) = send(&e, &body).await;
    assert_eq!((s, v["outcome"].as_str()), (200, Some("duplicate")));
    // 드물게 다른 event.id 로 같은 거래가 와도 원장은 거래 번호로 한 번만
    let again = event(
        e.user,
        "NON_RENEWING_PURCHASE",
        "credits_10",
        "GPA.1",
        "ev-1b",
    );
    send(&e, &again).await;
    assert_eq!(balance(&e).await, 10);
}

#[tokio::test]
async fn 앱스토어_상품_id_와_수량도_맞춘다() {
    let e = env().await;
    let mut body = event(
        e.user,
        "NON_RENEWING_PURCHASE",
        "com.beautychange.app.credits.50",
        "200001",
        "ev-2",
    );
    body["event"]["quantity"] = json!(2);
    send(&e, &body).await;
    assert_eq!(balance(&e).await, 100);
}

#[tokio::test]
async fn 환불되면_빼고_환불_취소면_다시_넣는다() {
    let e = env().await;
    send(
        &e,
        &event(e.user, "NON_RENEWING_PURCHASE", "credits_50", "T9", "a"),
    )
    .await;
    let mut refund = event(e.user, "CANCELLATION", "credits_50", "T9", "b");
    refund["event"]["cancel_reason"] = json!("CUSTOMER_SUPPORT");
    let (_, v) = send(&e, &refund).await;
    assert_eq!(v["outcome"], "revoked");
    assert_eq!(balance(&e).await, 0);
    let (_, v) = send(
        &e,
        &event(e.user, "REFUND_REVERSED", "credits_50", "T9", "c"),
    )
    .await;
    assert_eq!(v["outcome"], "granted");
    assert_eq!(balance(&e).await, 50);
}

#[tokio::test]
async fn 환불이_아닌_취소는_크레딧을_건드리지_않는다() {
    let e = env().await;
    send(
        &e,
        &event(e.user, "NON_RENEWING_PURCHASE", "credits_10", "T1", "a"),
    )
    .await;
    let mut c = event(e.user, "CANCELLATION", "credits_10", "T1", "b");
    c["event"]["cancel_reason"] = json!("UNKNOWN");
    let (_, v) = send(&e, &c).await;
    assert_eq!(v["outcome"], "ignored");
    assert_eq!(balance(&e).await, 10);
}

#[tokio::test]
async fn 인증_값이_틀리거나_없으면_401_이고_아무것도_안_넣는다() {
    let e = env().await;
    let body = event(e.user, "NON_RENEWING_PURCHASE", "credits_10", "T", "x");
    assert_eq!(post(&e, &body, &[]).await.0, 401);
    assert_eq!(
        post(&e, &body, &[("authorization", "Bearer wrong".into())])
            .await
            .0,
        401
    );
    assert_eq!(balance(&e).await, 0);
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM revenuecat_events")
        .fetch_one(&e.db)
        .await
        .unwrap();
    assert_eq!(n, 0);
}

#[tokio::test]
async fn 설정이_없으면_웹훅_경로가_없다() {
    let e = env_with(None).await;
    let body = event(e.user, "NON_RENEWING_PURCHASE", "credits_10", "T", "x");
    assert_eq!(send(&e, &body).await.0, 404);
}

fn sign(body: &str, t: i64) -> String {
    let mut mac = Hmac::<Sha256>::new_from_slice(HMAC_SECRET.as_bytes()).unwrap();
    mac.update(format!("{t}.{body}").as_bytes());
    format!("t={t},v1={}", hex::encode(mac.finalize().into_bytes()))
}

#[tokio::test]
async fn 서명을_켜면_맞는_서명만_받고_오래된_서명은_거절한다() {
    let e = env_with(Some(Settings::new(AUTH, Some(HMAC_SECRET), false))).await;
    let body = event(e.user, "NON_RENEWING_PURCHASE", "credits_10", "S1", "s1");
    let raw = body.to_string();
    let now = chrono::Utc::now().timestamp();
    let auth = ("authorization", AUTH.to_string());
    // 서명 없음
    assert_eq!(post(&e, &body, std::slice::from_ref(&auth)).await.0, 401);
    // 다른 본문의 서명
    let wrong = ("x-revenuecat-webhook-signature", sign("{}", now));
    assert_eq!(post(&e, &body, &[auth.clone(), wrong]).await.0, 401);
    // 10분 전 서명
    let old = ("x-revenuecat-webhook-signature", sign(&raw, now - 600));
    assert_eq!(post(&e, &body, &[auth.clone(), old]).await.0, 401);
    assert_eq!(balance(&e).await, 0);
    let ok = ("x-revenuecat-webhook-signature", sign(&raw, now));
    assert_eq!(post(&e, &body, &[auth, ok]).await.0, 200);
    assert_eq!(balance(&e).await, 10);
}

#[tokio::test]
async fn 샌드박스_구매는_운영_서버에서_반영하지_않는다() {
    let e = env().await;
    let mut body = event(e.user, "NON_RENEWING_PURCHASE", "credits_10", "SB", "sb");
    body["event"]["environment"] = json!("SANDBOX");
    let (s, v) = send(&e, &body).await;
    assert_eq!((s, v["outcome"].as_str()), (200, Some("sandbox")));
    assert_eq!(balance(&e).await, 0);

    let staging = env_with(Some(Settings::new(AUTH, None, true))).await;
    let mut body = event(
        staging.user,
        "NON_RENEWING_PURCHASE",
        "credits_10",
        "SB",
        "sb",
    );
    body["event"]["environment"] = json!("SANDBOX");
    send(&staging, &body).await;
    assert_eq!(balance(&staging).await, 10);
}

#[tokio::test]
async fn 모르는_사용자_상품_시험_이벤트는_200_으로_받고_표에_남긴다() {
    let e = env().await;
    let stranger = Uuid::now_v7();
    let (s, v) = send(
        &e,
        &event(stranger, "NON_RENEWING_PURCHASE", "credits_10", "N1", "n1"),
    )
    .await;
    assert_eq!((s, v["outcome"].as_str()), (200, Some("no_user")));
    let (_, v) = send(
        &e,
        &event(e.user, "NON_RENEWING_PURCHASE", "credits_999", "N2", "n2"),
    )
    .await;
    assert_eq!(v["outcome"], "unknown_product");
    let (_, v) = send(&e, &event(e.user, "TEST", "credits_10", "N3", "n3")).await;
    assert_eq!(v["outcome"], "test");
    let rows: Vec<(String, String)> =
        sqlx::query_as("SELECT id, outcome FROM revenuecat_events ORDER BY id")
            .fetch_all(&e.db)
            .await
            .unwrap();
    assert_eq!(
        rows,
        vec![
            ("n1".into(), "no_user".into()),
            ("n2".into(), "unknown_product".into()),
            ("n3".into(), "test".into())
        ]
    );
    assert_eq!(balance(&e).await, 0);
}

#[tokio::test]
async fn 본문이_깨지면_400() {
    let e = env().await;
    assert_eq!(send(&e, &json!({"event": {"type": "X"}})).await.0, 400);
}

async fn pro(env: &Env) -> Option<(String, Option<chrono::DateTime<chrono::Utc>>)> {
    sqlx::query_as(
        "SELECT status, expires_at FROM entitlements WHERE user_id = $1 AND product = 'pro'",
    )
    .bind(env.user)
    .fetch_optional(&env.db)
    .await
    .unwrap()
}

#[tokio::test]
async fn 구독_이벤트로_pro_상태가_바뀌고_늦게_온_옛_이벤트는_덮지_않는다() {
    let e = env().await;
    let mut buy = event(e.user, "INITIAL_PURCHASE", "pro:yearly", "P1", "p1");
    buy["event"]["expiration_at_ms"] = json!(1_800_000_000_000_i64);
    buy["event"]["event_timestamp_ms"] = json!(1_766_000_000_000_i64);
    send(&e, &buy).await;
    assert_eq!(pro(&e).await.unwrap().0, "active");

    let mut expired = event(e.user, "EXPIRATION", "pro:yearly", "P1", "p2");
    expired["event"]["event_timestamp_ms"] = json!(1_766_000_900_000_i64);
    send(&e, &expired).await;
    assert_eq!(pro(&e).await.unwrap().0, "expired");

    // 더 이른 시각의 갱신 이벤트가 늦게 도착 → 만료를 되돌리지 않는다
    let mut late = event(e.user, "RENEWAL", "pro:yearly", "P1", "p3");
    late["event"]["event_timestamp_ms"] = json!(1_766_000_500_000_i64);
    send(&e, &late).await;
    assert_eq!(pro(&e).await.unwrap().0, "expired");
}

#[tokio::test]
async fn pro_환불은_refunded_자동갱신만_끈_해지는_그대로() {
    let e = env().await;
    send(
        &e,
        &event(
            e.user,
            "INITIAL_PURCHASE",
            "com.beautychange.app.pro.monthly",
            "M1",
            "m1",
        ),
    )
    .await;
    let mut unsub = event(
        e.user,
        "CANCELLATION",
        "com.beautychange.app.pro.monthly",
        "M1",
        "m2",
    );
    unsub["event"]["cancel_reason"] = json!("UNSUBSCRIBE");
    unsub["event"]["event_timestamp_ms"] = json!(1_766_000_100_000_i64);
    send(&e, &unsub).await;
    assert_eq!(pro(&e).await.unwrap().0, "active");
    let mut refund = event(
        e.user,
        "CANCELLATION",
        "com.beautychange.app.pro.monthly",
        "M1",
        "m3",
    );
    refund["event"]["cancel_reason"] = json!("CUSTOMER_SUPPORT");
    refund["event"]["event_timestamp_ms"] = json!(1_766_000_200_000_i64);
    send(&e, &refund).await;
    assert_eq!(pro(&e).await.unwrap().0, "refunded");
}

#[tokio::test]
async fn 계정_옮기기는_받는_사람에게만() {
    let e = env().await;
    let body = json!({
        "api_version": "1.0",
        "event": {
            "id": "tr1", "type": "TRANSFER",
            "transferred_from": [Uuid::now_v7().to_string()],
            "transferred_to": [e.user.to_string()],
            "environment": "PRODUCTION"
        }
    });
    let (s, v) = send(&e, &body).await;
    assert_eq!((s, v["outcome"].as_str()), (200, Some("ignored")));
    let uid: Option<Uuid> =
        sqlx::query_scalar("SELECT user_id FROM revenuecat_events WHERE id = 'tr1'")
            .fetch_one(&e.db)
            .await
            .unwrap();
    assert_eq!(uid, Some(e.user));
}

async fn plan(env: &Env) -> Option<String> {
    sqlx::query_scalar("SELECT plan FROM entitlements WHERE user_id = $1 AND product = 'pro'")
        .bind(env.user)
        .fetch_one(&env.db)
        .await
        .unwrap()
}

#[tokio::test]
async fn pro_를_준_상품을_적고_상품_바꾸기_예약은_다음_갱신까지_그대로_둔다() {
    let e = env().await;
    let mut buy = event(e.user, "INITIAL_PURCHASE", "pro:monthly", "P1", "q1");
    buy["event"]["expiration_at_ms"] = json!(1_800_000_000_000_i64);
    send(&e, &buy).await;
    assert_eq!(plan(&e).await.as_deref(), Some("pro_monthly"));

    // PRODUCT_CHANGE 는 바로 적용이 아니다 (RevenueCat 문서) → 상품 칸 그대로
    let mut change = event(e.user, "PRODUCT_CHANGE", "pro:weekly", "P1", "q2");
    change["event"]["event_timestamp_ms"] = json!(1_766_000_100_000_i64);
    change["event"]["expiration_at_ms"] = json!(1_800_000_000_000_i64);
    send(&e, &change).await;
    assert_eq!(plan(&e).await.as_deref(), Some("pro_monthly"));

    // 새 상품은 갱신으로 온다
    let mut renew = event(
        e.user,
        "RENEWAL",
        "com.beautychange.app.pro.weekly",
        "P2",
        "q3",
    );
    renew["event"]["event_timestamp_ms"] = json!(1_766_000_200_000_i64);
    renew["event"]["expiration_at_ms"] = json!(1_800_000_000_000_i64);
    send(&e, &renew).await;
    assert_eq!(plan(&e).await.as_deref(), Some("pro_weekly"));
}

// ───────────── 감사 2026-12-26 (ADR 0070) ─────────────

async fn new_user(env: &Env) -> Uuid {
    sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(&env.db)
        .await
        .unwrap()
}

async fn merge(env: &Env, from: Uuid, to: Uuid) {
    let mut tx = env.db.begin().await.unwrap();
    bc_api::account::merge_anonymous(&mut tx, from, to)
        .await
        .unwrap();
    tx.commit().await.unwrap();
}

fn at(mut e: Value, ms: i64) -> Value {
    e["event"]["event_timestamp_ms"] = json!(ms);
    e
}

fn until(mut e: Value, days: i64) -> Value {
    let t = chrono::Utc::now() + chrono::Duration::days(days);
    e["event"]["expiration_at_ms"] = json!(t.timestamp_millis());
    e
}

#[tokio::test]
async fn 익명으로_산_것의_소식은_합쳐진_계정에_붙는다() {
    let env = env().await;
    let anon = new_user(&env).await;
    send(
        &env,
        &event(anon, "NON_RENEWING_PURCHASE", "credits_10", "t1", "e1"),
    )
    .await;
    merge(&env, anon, env.user).await;
    assert_eq!(balance(&env).await, 10);
    // 로그인한 뒤에 도착한 구매와 환불. 스토어는 여전히 예전 번호를 부른다.
    let (_, v) = send(
        &env,
        &event(anon, "NON_RENEWING_PURCHASE", "credits_10", "t2", "e2"),
    )
    .await;
    assert_eq!(v["outcome"], "granted");
    assert_eq!(balance(&env).await, 20);
    let mut refund = event(anon, "CANCELLATION", "credits_10", "t1", "e3");
    refund["event"]["cancel_reason"] = json!("CUSTOMER_SUPPORT");
    send(&env, &refund).await;
    assert_eq!(balance(&env).await, 10);
    let renewal = until(event(anon, "RENEWAL", "pro:monthly", "t9", "e4"), 30);
    send(&env, &renewal).await;
    assert_eq!(pro(&env).await.unwrap().0, "active");
}

#[tokio::test]
async fn 계정의_끝난_pro_가_익명에서_산_살아_있는_pro_를_지우지_않는다() {
    let env = env().await;
    let old = until(
        event(env.user, "EXPIRATION", "pro:monthly", "t0", "e0"),
        -40,
    );
    send(&env, &old).await;
    let anon = new_user(&env).await;
    let live = until(
        event(anon, "INITIAL_PURCHASE", "pro:yearly", "t1", "e1"),
        365,
    );
    send(&env, &live).await;
    merge(&env, anon, env.user).await;
    assert_eq!(pro(&env).await.unwrap().0, "active");
    assert_eq!(plan(&env).await.as_deref(), Some("pro_yearly"));
}

#[tokio::test]
async fn 환불_바로_뒤에_만료가_와도_그_기간에_준_크레딧을_거둔다() {
    let env = env().await;
    let t = 1_766_000_000_000;
    let buy = until(
        event(env.user, "INITIAL_PURCHASE", "pro:monthly", "t1", "e1"),
        30,
    );
    send(&env, &at(buy, t)).await;
    bc_api::pro_credits::sweep(&env.db).await.unwrap();
    assert_eq!(balance(&env).await, 10);
    let mut refund = event(env.user, "CANCELLATION", "pro:monthly", "t1", "e2");
    refund["event"]["cancel_reason"] = json!("CUSTOMER_SUPPORT");
    send(&env, &at(refund, t + 1)).await;
    let end = until(event(env.user, "EXPIRATION", "pro:monthly", "t1", "e3"), 0);
    send(&env, &at(end, t + 2)).await;
    bc_api::pro_credits::sweep(&env.db).await.unwrap();
    assert_eq!(balance(&env).await, 0);
}

#[tokio::test]
async fn 예전_상품의_환불은_지금_쓰는_구독을_끄지_않는다() {
    let env = env().await;
    let t = 1_766_000_000_000;
    let now = until(
        event(env.user, "INITIAL_PURCHASE", "pro:yearly", "t2", "e1"),
        365,
    );
    send(&env, &at(now, t)).await;
    let mut refund = event(env.user, "CANCELLATION", "pro:weekly", "t1", "e2");
    refund["event"]["cancel_reason"] = json!("CUSTOMER_SUPPORT");
    let (_, v) = send(&env, &at(refund, t + 1)).await;
    assert_eq!(v["outcome"], "ignored");
    assert_eq!(pro(&env).await.unwrap().0, "active");
}
