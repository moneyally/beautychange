//! 분석 이벤트 (ADR 0047): 추적 계획에 있는 것만, 누구인지 모르게, 기간이 지나면 지운다.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::{AppState, events, router};
use serde_json::{Value, json};
use tower::ServiceExt;

const SESSION: &str = "8c7a1f60-3a5b-4a0e-9d55-1f6f0b7f2a11";

async fn env() -> (Router, sqlx::PgPool) {
    let db = common::fresh_db().await;
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    (app, db)
}

async fn post(app: &Router, body: Value) -> u16 {
    let req = Request::post("/v1/events")
        .header("content-type", "application/json")
        .body(Body::from(body.to_string()))
        .unwrap();
    app.clone().oneshot(req).await.unwrap().status().as_u16()
}

#[tokio::test]
async fn 아는_이벤트만_넣고_모르거나_틀린_것은_그것만_버린다() {
    let (app, db) = env().await;
    let s = post(
        &app,
        json!({ "session": SESSION, "events": [
            { "name": "onboarding_complete" },
            { "name": "launch_film", "props": { "action": "pulled" }, "ago_ms": 60000 },
            { "name": "launch_film", "props": { "action": "hacked" } },
            { "name": "launch_film", "props": { "action": "shown", "photo": "a.jpg" } },
            { "name": "launch_film" },
            { "name": "no_such_event" },
            { "name": "tool_open", "props": { "tool": "x".repeat(65) } },
        ]}),
    )
    .await;
    assert_eq!(s, 204);
    let rows: Vec<(String, Value, String, i64)> = sqlx::query_as(
        "SELECT name, props, session::text, extract(epoch FROM now() - ts)::bigint
         FROM events ORDER BY ts DESC",
    )
    .fetch_all(&db)
    .await
    .unwrap();
    assert_eq!(rows.len(), 2);
    assert_eq!(
        (rows[0].0.as_str(), &rows[0].1),
        ("onboarding_complete", &json!({}))
    );
    assert_eq!(rows[1].1, json!({ "action": "pulled" }));
    assert_eq!(rows[1].2, SESSION);
    assert!(
        (59..=62).contains(&rows[1].3),
        "보낸 시각이 아니라 일어난 시각: {}",
        rows[1].3
    );
}

#[tokio::test]
async fn 너무_많이_보내거나_번호가_없으면_받지_않는다() {
    let (app, db) = env().await;
    let many: Vec<Value> = (0..=events::BATCH_MAX)
        .map(|_| json!({ "name": "session_start" }))
        .collect();
    assert_eq!(
        post(&app, json!({ "session": SESSION, "events": many })).await,
        400
    );
    let s = post(&app, json!({ "events": [{ "name": "session_start" }] })).await;
    assert!((400..500).contains(&s));
    let big = "x".repeat(events::BODY_MAX + 1);
    let s = post(
        &app,
        json!({ "session": SESSION, "events": [{ "name": big }] }),
    )
    .await;
    assert_eq!(s, 413);
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM events")
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(n, 0);
}

#[tokio::test]
async fn 보관_기간이_지나면_지운다() {
    let (_, db) = env().await;
    sqlx::query(
        "INSERT INTO events (name, ts) VALUES
         ('session_start', now() - interval '181 days'), ('session_start', now() - interval '179 days')",
    )
    .execute(&db)
    .await
    .unwrap();
    assert_eq!(events::sweep(&db, 180).await.unwrap(), 1);
    assert_eq!(events::sweep(&db, 180).await.unwrap(), 0);
}

#[tokio::test]
async fn 이름이_아닌_글이나_큰_속성은_버리고_한_주소가_넘치게_보내면_막는다() {
    let (app, db) = env().await;
    let s = post(
        &app,
        json!({ "session": SESSION, "events": [
            { "name": "tool_open", "props": { "tool": "face.slim" } },
            { "name": "tool_open", "props": { "tool": "안녕하세요 제 이름은" } },
            { "name": "tool_open", "props": { "tool": "a b" } },
        ]}),
    )
    .await;
    assert_eq!(s, 204);
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM events")
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(n, 1);
    let saved = |n: usize| {
        let tools: Vec<String> = (0..n).map(|i| format!("{i:060}")).collect();
        let v = json!({ "source": "camera", "format": "jpeg", "hdr": false, "tools_used": tools });
        events::known("export_success", v.as_object().unwrap())
    };
    assert!(saved(10) && !saved(40));

    let many: Vec<Value> = (0..events::BATCH_MAX)
        .map(|_| json!({ "name": "session_start" }))
        .collect();
    let from = |ip: &'static str| {
        let (app, many) = (app.clone(), many.clone());
        async move {
            let req = Request::post("/v1/events")
                .header("content-type", "application/json")
                .header("x-forwarded-for", ip)
                .body(Body::from(
                    json!({ "session": SESSION, "events": many }).to_string(),
                ))
                .unwrap();
            app.oneshot(req).await.unwrap().status().as_u16()
        }
    };
    for _ in 0..600 / events::BATCH_MAX {
        assert_eq!(from("203.0.113.9").await, 204);
    }
    assert_eq!(from("203.0.113.9").await, 429);
    assert_eq!(from("198.51.100.1").await, 204, "다른 사람은 그대로");
}

#[tokio::test]
async fn 표가_정한_크기를_넘었는지_잰다() {
    let (_, db) = env().await;
    assert!(!events::too_big(&db, events::TABLE_MAX_BYTES).await.unwrap());
    assert!(events::too_big(&db, 0).await.unwrap());
}
