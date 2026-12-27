//! AI 결과 신고 (ADR 0022): 앱 안에서 신고 → 그 결과는 다시 안 내줌 → 운영자 목록·처리.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::storage::{BoxFut, LocalStorage, Storage};
use bc_api::{
    AppState,
    ai::{
        AiService,
        crypto::EncryptedStorage,
        openai::{EditError, EditRequest, ImageEditor},
        reports::admin_hash,
    },
    router,
};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use std::sync::Arc;
use tower::ServiceExt;
use uuid::Uuid;

const PNG: &[u8] = b"\x89PNG\r\n\x1a\nfake-png-body";
const KEY: &str = "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY=";
const ADMIN: &str = "admin-token-0123456789abcdef0123456789abcdef";

struct OkEditor;

impl ImageEditor for OkEditor {
    fn edit(&self, req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        let n = req.n;
        Box::pin(async move { Ok((0..n).map(|i| format!("result-{i}").into_bytes()).collect()) })
    }
}

struct Env {
    app: Router,
    svc: Arc<AiService>,
    db: sqlx::PgPool,
}

async fn env(admin: bool) -> Env {
    let db = common::fresh_db().await;
    let dir = std::env::temp_dir().join(format!("bc_rep_{}", Uuid::now_v7().simple()));
    let disk: Arc<dyn Storage> = Arc::new(LocalStorage::new(&dir));
    let svc = Arc::new(AiService {
        db: db.clone(),
        storage: Arc::new(EncryptedStorage::new(disk, KEY).unwrap()),
        editor: Arc::new(OkEditor),
        words: common::words("{}"),
        retention_hours: 24,
    });
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: Some(svc.clone()),
        free_credits: 10,
        admin_token_hash: admin.then(|| admin_hash(ADMIN)),
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    Env { app, svc, db }
}

async fn call(app: &Router, req: Request<Body>) -> (u16, Value) {
    let res = app.clone().oneshot(req).await.unwrap();
    let s = res.status().as_u16();
    let b = res.into_body().collect().await.unwrap().to_bytes();
    (s, serde_json::from_slice(&b).unwrap_or(Value::Null))
}

async fn device(env: &Env) -> String {
    let (s, v) = call(
        &env.app,
        Request::post("/v1/devices")
            .header("content-type", "application/json")
            .body(Body::from(json!({ "birth_year": 1998 }).to_string()))
            .unwrap(),
    )
    .await;
    assert_eq!(s, 201);
    v["token"].as_str().unwrap().to_string()
}

async fn try_job(env: &Env, token: &str, client_key: Option<&str>) -> (u16, Value) {
    let boundary = "b0";
    let mut body = Vec::new();
    let key = client_key.map(|k| ("client_key", k));
    for (k, v) in [("template", "studio_profile"), ("variants", "2")]
        .into_iter()
        .chain(key)
    {
        body.extend(
            format!("--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n")
                .as_bytes(),
        );
    }
    body.extend(
        format!("--{boundary}\r\nContent-Disposition: form-data; name=\"image\"; filename=\"p\"\r\nContent-Type: application/octet-stream\r\n\r\n")
            .as_bytes(),
    );
    body.extend(PNG);
    body.extend(format!("\r\n--{boundary}--\r\n").as_bytes());
    call(
        &env.app,
        Request::post("/v1/ai/jobs")
            .header("authorization", format!("Bearer {token}"))
            .header(
                "content-type",
                format!("multipart/form-data; boundary={boundary}"),
            )
            .body(Body::from(body))
            .unwrap(),
    )
    .await
}

/// 결과 2장짜리 작업을 만들고 끝낸다.
async fn done_job(env: &Env, token: &str) -> String {
    let (s, v) = try_job(env, token, None).await;
    assert_eq!(s, 202, "{v}");
    assert!(env.svc.work_once().await.unwrap());
    v["id"].as_str().unwrap().to_string()
}

async fn report(env: &Env, token: &str, id: &str, n: u32, body: Value) -> (u16, Value) {
    call(
        &env.app,
        Request::post(format!("/v1/ai/jobs/{id}/results/{n}/report"))
            .header("authorization", format!("Bearer {token}"))
            .header("content-type", "application/json")
            .body(Body::from(body.to_string()))
            .unwrap(),
    )
    .await
}

async fn result(env: &Env, token: &str, id: &str, n: u32) -> u16 {
    call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{id}/results/{n}"))
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await
    .0
}

async fn admin(
    env: &Env,
    method: &str,
    path: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (u16, Value) {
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
    call(&env.app, req).await
}

#[tokio::test]
async fn 신고한_결과는_다시_내주지_않고_다른_장은_그대로다() {
    let env = env(false).await;
    let t = device(&env).await;
    let id = done_job(&env, &t).await;
    assert_eq!(result(&env, &t, &id, 0).await, 200);
    let (s, v) = report(
        &env,
        &t,
        &id,
        0,
        json!({ "reason": "sexual", "note": "  이상해요 " }),
    )
    .await;
    assert_eq!(s, 201, "{v}");
    assert_eq!(result(&env, &t, &id, 0).await, 410);
    assert_eq!(result(&env, &t, &id, 1).await, 200);
    let (note, template): (Option<String>, String) =
        sqlx::query_as("SELECT note, template FROM ai_reports")
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert_eq!(note.as_deref(), Some("이상해요"));
    assert_eq!(template, "studio_profile");
}

#[tokio::test]
async fn 같은_장을_두_번_신고해도_한_줄이고_마지막_이유로_고친다() {
    let env = env(false).await;
    let t = device(&env).await;
    let id = done_job(&env, &t).await;
    assert_eq!(
        report(&env, &t, &id, 1, json!({ "reason": "other" }))
            .await
            .0,
        201
    );
    assert_eq!(
        report(&env, &t, &id, 1, json!({ "reason": "violent" }))
            .await
            .0,
        201
    );
    let rows: Vec<(String,)> = sqlx::query_as("SELECT reason FROM ai_reports")
        .fetch_all(&env.db)
        .await
        .unwrap();
    assert_eq!(rows, vec![("violent".to_string(),)]);
}

#[tokio::test]
async fn 남의_작업_없는_장_틀린_이유는_거절한다() {
    let env = env(false).await;
    let t = device(&env).await;
    let other = device(&env).await;
    let id = done_job(&env, &t).await;
    assert_eq!(
        report(&env, &other, &id, 0, json!({ "reason": "other" }))
            .await
            .0,
        404
    );
    assert_eq!(
        report(&env, &t, &id, 2, json!({ "reason": "other" }))
            .await
            .0,
        404
    );
    let (s, v) = report(&env, &t, &id, 0, json!({ "reason": "boring" })).await;
    assert_eq!((s, v["error"]["code"].as_str()), (400, Some("bad_reason")));
    let long = "가".repeat(501);
    let (s, v) = report(&env, &t, &id, 0, json!({ "reason": "other", "note": long })).await;
    assert_eq!(
        (s, v["error"]["code"].as_str()),
        (400, Some("note_too_long"))
    );
    let (s, _) = call(
        &env.app,
        Request::post(format!("/v1/ai/jobs/{id}/results/0/report"))
            .header("content-type", "application/json")
            .body(Body::from(json!({ "reason": "other" }).to_string()))
            .unwrap(),
    )
    .await;
    assert_eq!(s, 401);
}

#[tokio::test]
async fn 결과가_지워진_뒤에도_신고는_받는다() {
    let env = env(false).await;
    let t = device(&env).await;
    let id = done_job(&env, &t).await;
    sqlx::query("UPDATE ai_jobs SET expires_at = now() - interval '1 hour'")
        .execute(&env.db)
        .await
        .unwrap();
    assert_eq!(
        report(&env, &t, &id, 0, json!({ "reason": "likeness" }))
            .await
            .0,
        201
    );
}

#[tokio::test]
async fn 운영자는_토큰으로만_목록을_보고_처리한다() {
    let env = env(true).await;
    let t = device(&env).await;
    let id = done_job(&env, &t).await;
    report(&env, &t, &id, 0, json!({ "reason": "hateful" })).await;
    report(&env, &t, &id, 1, json!({ "reason": "other" })).await;

    assert_eq!(
        admin(&env, "GET", "/v1/admin/ai/reports", None, None)
            .await
            .0,
        401
    );
    assert_eq!(
        admin(&env, "GET", "/v1/admin/ai/reports", Some(&t), None)
            .await
            .0,
        401,
        "사용자 토큰으로는 안 된다"
    );
    let (s, v) = admin(&env, "GET", "/v1/admin/ai/reports", Some(ADMIN), None).await;
    assert_eq!(s, 200, "{v}");
    assert_eq!(v["items"].as_array().unwrap().len(), 2);
    assert_eq!(
        v["by_template"][0],
        json!({ "template": "studio_profile", "open": 2 })
    );

    let rid = v["items"][0]["id"].as_str().unwrap();
    let (s, _) = admin(
        &env,
        "POST",
        &format!("/v1/admin/ai/reports/{rid}"),
        Some(ADMIN),
        Some(json!({ "status": "actioned" })),
    )
    .await;
    assert_eq!(s, 204);
    let (_, v) = admin(&env, "GET", "/v1/admin/ai/reports", Some(ADMIN), None).await;
    assert_eq!(v["items"].as_array().unwrap().len(), 1);
    let (_, v) = admin(
        &env,
        "GET",
        "/v1/admin/ai/reports?status=actioned",
        Some(ADMIN),
        None,
    )
    .await;
    assert_eq!(v["items"][0]["reason"], "hateful");
    let (s, _) = admin(
        &env,
        "POST",
        &format!("/v1/admin/ai/reports/{rid}"),
        Some(ADMIN),
        Some(json!({ "status": "open" })),
    )
    .await;
    assert_eq!(s, 400, "다시 열기는 없다");
}

#[tokio::test]
async fn 운영자_토큰이_없는_서버는_운영자_경로가_없는_것처럼_답한다() {
    let env = env(false).await;
    assert_eq!(
        admin(&env, "GET", "/v1/admin/ai/reports", Some(ADMIN), None)
            .await
            .0,
        404
    );
}

async fn mine(env: &Env, token: &str) -> (u16, Value) {
    call(
        &env.app,
        Request::get("/v1/ai/reports")
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await
}

#[tokio::test]
async fn 내_신고_내역은_내_것만_새것부터_처리_상태와_함께_보인다() {
    let env = env(true).await;
    let t = device(&env).await;
    let other = device(&env).await;
    let id = done_job(&env, &t).await;
    let other_id = done_job(&env, &other).await;
    report(
        &env,
        &t,
        &id,
        0,
        json!({ "reason": "hateful", "note": "메모" }),
    )
    .await;
    report(&env, &t, &id, 1, json!({ "reason": "other" })).await;
    report(&env, &other, &other_id, 0, json!({ "reason": "sexual" })).await;

    let (_, v) = admin(&env, "GET", "/v1/admin/ai/reports", Some(ADMIN), None).await;
    let first = v["items"]
        .as_array()
        .unwrap()
        .iter()
        .find(|r| r["reason"] == "hateful")
        .unwrap()["id"]
        .as_str()
        .unwrap()
        .to_string();
    admin(
        &env,
        "POST",
        &format!("/v1/admin/ai/reports/{first}"),
        Some(ADMIN),
        Some(json!({ "status": "actioned" })),
    )
    .await;

    let (s, v) = mine(&env, &t).await;
    assert_eq!(s, 200, "{v}");
    let items = v["items"].as_array().unwrap();
    assert_eq!(items.len(), 2, "다른 사람 신고는 없다");
    assert_eq!(items[0]["reason"], "other", "새것부터");
    assert_eq!(items[0]["status"], "open");
    assert_eq!(items[1]["status"], "actioned");
    assert_eq!(items[1]["template"], "studio_profile");
    assert!(items[1].get("note").is_none(), "메모는 돌려주지 않는다");

    let (s, v) = mine(&env, &other).await;
    assert_eq!((s, v["items"].as_array().unwrap().len()), (200, 1));
    let (s, _) = call(
        &env.app,
        Request::get("/v1/ai/reports").body(Body::empty()).unwrap(),
    )
    .await;
    assert_eq!(s, 401);
}

#[tokio::test]
async fn 일년_지난_신고는_정리_때_지우고_최근_신고는_남긴다() {
    let env = env(false).await;
    let t = device(&env).await;
    let id = done_job(&env, &t).await;
    report(&env, &t, &id, 0, json!({ "reason": "other" })).await;
    report(&env, &t, &id, 1, json!({ "reason": "violent" })).await;
    sqlx::query(
        "UPDATE ai_reports SET created_at = now() - interval '366 days' WHERE result_n = 0",
    )
    .execute(&env.db)
    .await
    .unwrap();
    env.svc.sweep().await.unwrap();
    let left: Vec<(i32,)> = sqlx::query_as("SELECT result_n FROM ai_reports")
        .fetch_all(&env.db)
        .await
        .unwrap();
    assert_eq!(left, vec![(1,)]);
}

// ── 신고가 쌓인 템플릿 멈추기 (ADR 0058) ─────────────────────────

async fn paused(env: &Env) -> Value {
    let (s, v) = call(
        &env.app,
        Request::get("/v1/ai/templates/popular")
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 200);
    v["paused"].clone()
}

/// 서로 다른 사람 n 명이 각자 만든 결과를 신고한다.
async fn reported_by(env: &Env, n: usize, reason: &str) {
    for _ in 0..n {
        let t = device(env).await;
        let id = done_job(env, &t).await;
        // 한 사람이 두 장을 신고해도 한 명.
        for k in 0..2 {
            let (s, _) = report(env, &t, &id, k, json!({ "reason": reason })).await;
            assert_eq!(s, 201);
        }
    }
}

async fn admin_close(env: &Env, status: &str, token: &str) -> (u16, Value) {
    call(
        &env.app,
        Request::post("/v1/admin/ai/templates/studio_profile/reports")
            .header("authorization", format!("Bearer {token}"))
            .header("content-type", "application/json")
            .body(Body::from(json!({ "status": status }).to_string()))
            .unwrap(),
    )
    .await
}

#[tokio::test]
async fn 다섯_명이_신고하면_멈추고_운영자가_처리하면_다시_열린다() {
    let env = env(true).await;
    reported_by(&env, 4, "other").await;
    assert_eq!(paused(&env).await, json!([]), "네 명까지는 그대로");
    let early = device(&env).await;
    let (_, first) = try_job(&env, &early, Some("k-1")).await;
    assert!(env.svc.work_once().await.unwrap());
    reported_by(&env, 1, "other").await;
    assert_eq!(paused(&env).await, json!(["studio_profile"]));
    // 멈추기 전에 보낸 요청을 다시 보내면 (전파가 끊겨서) 그 작업을 그대로 돌려준다.
    let (s, again) = try_job(&env, &early, Some("k-1")).await;
    assert_eq!((s, &again["id"]), (202, &first["id"]));

    // 멈춘 템플릿은 새로 못 만들고 크레딧도 안 빠진다.
    let t = device(&env).await;
    let (s, v) = try_job(&env, &t, None).await;
    assert_eq!(
        (s, v["error"]["code"].as_str()),
        (409, Some("template_paused"))
    );
    let (_, me) = call(
        &env.app,
        Request::get("/v1/me")
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(me["credits"], 10);

    assert_eq!(admin_close(&env, "dismissed", "wrong").await.0, 401);
    assert_eq!(admin_close(&env, "open", ADMIN).await.0, 400);
    assert_eq!(
        admin_close(&env, "dismissed", ADMIN).await,
        (200, json!({ "changed": 10 }))
    );
    assert_eq!(paused(&env).await, json!([]));
    assert_eq!(try_job(&env, &t, None).await.0, 202);
}

#[tokio::test]
async fn 성적이거나_미성년_신고는_세_명이면_멈춘다() {
    let env = env(false).await;
    reported_by(&env, 2, "minor").await;
    assert_eq!(paused(&env).await, json!([]));
    reported_by(&env, 1, "sexual").await;
    assert_eq!(paused(&env).await, json!(["studio_profile"]));
}

#[tokio::test]
async fn 아주_많이_쓰는_템플릿은_쓴_사람에_견줘_적은_신고로는_안_멈춘다() {
    let env = env(false).await;
    // 최근 쓴 사람 200명 (+신고한 5명) → 5명은 5% 가 안 된다.
    sqlx::query(
        "WITH u AS (INSERT INTO users SELECT FROM generate_series(1, 200) RETURNING id)
         INSERT INTO ai_jobs (kind, status, user_id, payload)
         SELECT 'ai_template', 'done', id, '{\"template\": \"studio_profile\"}' FROM u",
    )
    .execute(&env.db)
    .await
    .unwrap();
    reported_by(&env, 5, "other").await;
    assert_eq!(paused(&env).await, json!([]));
    reported_by(&env, 6, "other").await;
    assert_eq!(paused(&env).await, json!(["studio_profile"]));
}

#[tokio::test]
async fn 사용자가_말을_적는_템플릿은_신고로_안_멈춘다() {
    let env = env(false).await;
    for _ in 0..3 {
        reported_by(&env, 2, "sexual").await;
        sqlx::query("UPDATE ai_reports SET template = 'free_edit'")
            .execute(&env.db)
            .await
            .unwrap();
    }
    assert_eq!(paused(&env).await, json!([]));
}

/// 운영자 요금 보기 (소담 `.사용량`): 운영자 토큰으로만, 날·모델·쓰임새마다 달러와 캐시 적중 비율.
#[tokio::test]
async fn 운영자는_토큰으로만_ai_요금을_본다() {
    let env = env(true).await;
    assert_eq!(
        admin(&env, "GET", "/v1/admin/ai/usage", None, None).await.0,
        401
    );
    sqlx::query(
        "INSERT INTO ai_usage (day, model, purpose, input, cached, written, output, calls, micro)
         VALUES ($1, 'gpt-6-luna', 'agent', 10000, 7500, 0, 400, 3, 250000)",
    )
    .bind(bc_api::ai::usage::today())
    .execute(&env.db)
    .await
    .unwrap();
    let (s, v) = admin(&env, "GET", "/v1/admin/ai/usage?days=1", Some(ADMIN), None).await;
    assert_eq!(s, 200, "{v}");
    let row = &v["items"][0];
    assert_eq!(row["purpose"], "agent");
    assert_eq!(row["cache_rate"], 0.75);
    assert_eq!(row["usd"], 0.25);
    assert_eq!(v["today_usd"], 0.25);
    assert!(v["daily_usd"].as_f64().unwrap() > 0.0);
}
