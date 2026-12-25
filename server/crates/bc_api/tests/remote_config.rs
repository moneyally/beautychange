//! 원격 설정 (설계서 11.3): SSOT 키·형식이 맞는 값만 앱으로, 운영자만 바꾼다.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::{AppState, ai::reports::admin_hash, router};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use tower::ServiceExt;

const ADMIN: &str = "admin-token-0123456789abcdef0123456789abcdef";

struct Env {
    app: Router,
    db: sqlx::PgPool,
}

async fn env() -> Env {
    let db = common::fresh_db().await;
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: Some(admin_hash(ADMIN)),
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    Env { app, db }
}

async fn send(
    env: &Env,
    method: &str,
    path: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (u16, Value, Option<String>) {
    let mut req = Request::builder().method(method).uri(path);
    if let Some(t) = token {
        req = req.header("authorization", format!("Bearer {t}"));
    }
    let req = match body {
        Some(b) => req
            .header("content-type", "application/json")
            .body(Body::from(b.to_string())),
        None => req.body(Body::empty()),
    }
    .unwrap();
    let res = env.app.clone().oneshot(req).await.unwrap();
    let s = res.status().as_u16();
    let cache = res
        .headers()
        .get("cache-control")
        .map(|v| v.to_str().unwrap().to_owned());
    let b = res.into_body().collect().await.unwrap().to_bytes();
    (s, serde_json::from_slice(&b).unwrap_or(Value::Null), cache)
}

async fn values(env: &Env) -> Value {
    let (s, v, cache) = send(env, "GET", "/v1/config", None, None).await;
    assert_eq!(s, 200);
    assert_eq!(cache.as_deref(), Some("public, max-age=300"));
    v["values"].clone()
}

#[tokio::test]
async fn 바꾼_값이_없으면_빈_목록_앱은_생성_기본값을_쓴다() {
    let env = env().await;
    assert_eq!(values(&env).await, json!({}));
}

#[tokio::test]
async fn 운영자가_바꾼_값을_내려주고_지우면_기본값으로_돌아간다() {
    let env = env().await;
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/paywall_variant",
        Some(ADMIN),
        Some(json!({ "value": "b" })),
    )
    .await;
    assert_eq!(s, 204);
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/filter_swipe_commit_velocity",
        Some(ADMIN),
        Some(json!({ "value": 650 })),
    )
    .await;
    assert_eq!(s, 204, "double 키는 정수 표기도 받는다");
    // 같은 키를 다시 넣으면 덮어쓴다.
    send(
        &env,
        "PUT",
        "/v1/admin/config/paywall_variant",
        Some(ADMIN),
        Some(json!({ "value": "c" })),
    )
    .await;
    assert_eq!(
        values(&env).await,
        json!({ "paywall_variant": "c", "filter_swipe_commit_velocity": 650 })
    );

    let (s, _, _) = send(
        &env,
        "DELETE",
        "/v1/admin/config/paywall_variant",
        Some(ADMIN),
        None,
    )
    .await;
    assert_eq!(s, 204);
    assert_eq!(
        values(&env).await,
        json!({ "filter_swipe_commit_velocity": 650 })
    );
}

#[tokio::test]
async fn 모르는_키나_형식이_틀린_값은_받지_않는다() {
    let env = env().await;
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/not_a_key",
        Some(ADMIN),
        Some(json!({ "value": 1 })),
    )
    .await;
    assert_eq!(s, 404);
    let (s, v, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/trial_days",
        Some(ADMIN),
        Some(json!({ "value": "3" })),
    )
    .await;
    assert_eq!(s, 400);
    assert_eq!(v["error"]["code"], "bad_value");
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/show_lifetime",
        Some(ADMIN),
        Some(json!({ "value": 1 })),
    )
    .await;
    assert_eq!(s, 400);
    assert_eq!(values(&env).await, json!({}));
}

#[tokio::test]
async fn 표를_손으로_고쳐_틀린_값이_들어가도_앱으로_내보내지_않는다() {
    let env = env().await;
    sqlx::query(
        "INSERT INTO remote_config (key, value) VALUES \
         ('trial_days', '\"seven\"'), ('ghost_key', '1'), ('show_lifetime', 'true')",
    )
    .execute(&env.db)
    .await
    .unwrap();
    assert_eq!(values(&env).await, json!({ "show_lifetime": true }));
}

#[tokio::test]
async fn 운영자_토큰이_없으면_못_바꾼다() {
    let env = env().await;
    let body = Some(json!({ "value": "b" }));
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/paywall_variant",
        None,
        body.clone(),
    )
    .await;
    assert_eq!(s, 401);
    let (s, _, _) = send(
        &env,
        "PUT",
        "/v1/admin/config/paywall_variant",
        Some("wrong"),
        body,
    )
    .await;
    assert_eq!(s, 401);
    assert_eq!(values(&env).await, json!({}));
}
