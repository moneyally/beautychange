//! 템플릿 인기 수: 최근 14일 끝까지 만든 작업만, 템플릿별 수만, 전체가 적으면 빈 목록.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::storage::{BoxFut, LocalStorage, Storage};
use bc_api::{
    AppState,
    ai::{
        AiService,
        crypto::EncryptedStorage,
        openai::{EditError, EditRequest, ImageEditor},
    },
    router,
};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use std::sync::Arc;
use tower::ServiceExt;
use uuid::Uuid;

const KEY: &str = "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=";

struct NoEditor;

impl ImageEditor for NoEditor {
    fn edit(&self, _: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        Box::pin(async { Ok(vec![]) })
    }
}

async fn env(with_ai: bool) -> (Router, sqlx::PgPool) {
    let db = common::fresh_db().await;
    let dir = std::env::temp_dir().join(format!("bc_pop_{}", Uuid::now_v7().simple()));
    let disk: Arc<dyn Storage> = Arc::new(LocalStorage::new(&dir));
    let svc = Arc::new(AiService {
        db: db.clone(),
        storage: Arc::new(EncryptedStorage::new(disk, KEY).unwrap()),
        editor: Arc::new(NoEditor),
        words: common::words("{}"),
        retention_hours: 24,
    });
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: with_ai.then_some(svc),
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    (app, db)
}

async fn jobs(db: &sqlx::PgPool, template: &str, status: &str, n: i64, days_ago: i32) {
    sqlx::query(
        "INSERT INTO ai_jobs (kind, status, payload, created_at) \
         SELECT 'ai_template', $2, jsonb_build_object('template', $1::text), now() - make_interval(days => $4) \
         FROM generate_series(1, $3)",
    )
    .bind(template)
    .bind(status)
    .bind(n)
    .bind(days_ago)
    .execute(db)
    .await
    .unwrap();
}

async fn popular(app: &Router) -> (u16, Value, Option<String>) {
    let res = app
        .clone()
        .oneshot(
            Request::get("/v1/ai/templates/popular")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let s = res.status().as_u16();
    let cache = res
        .headers()
        .get("cache-control")
        .map(|v| v.to_str().unwrap().to_owned());
    let b = res.into_body().collect().await.unwrap().to_bytes();
    (s, serde_json::from_slice(&b).unwrap_or(Value::Null), cache)
}

#[tokio::test]
async fn 적게_쓰였으면_빈_목록() {
    let (app, db) = env(true).await;
    jobs(&db, "idol_photo", "done", 29, 1).await;
    let (s, v, cache) = popular(&app).await;
    assert_eq!(s, 200);
    assert_eq!(cache.as_deref(), Some("public, max-age=600"));
    assert_eq!(v, json!({ "window_days": 14, "counts": {}, "paused": [] }));
}

#[tokio::test]
async fn 최근_14일_끝까지_만든_것만_템플릿별로_센다() {
    let (app, db) = env(true).await;
    jobs(&db, "idol_photo", "done", 20, 1).await;
    jobs(&db, "id_photo", "done", 10, 13).await;
    jobs(&db, "id_photo", "failed", 50, 1).await;
    jobs(&db, "idol_photo", "done", 50, 15).await;
    jobs(&db, "id_photo", "queued", 5, 0).await;
    let (_, v, _) = popular(&app).await;
    assert_eq!(v["counts"], json!({ "idol_photo": 20, "id_photo": 10 }));
}

#[tokio::test]
async fn ai_를_끈_서버는_503() {
    let (app, _) = env(false).await;
    assert_eq!(popular(&app).await.0, 503);
}
