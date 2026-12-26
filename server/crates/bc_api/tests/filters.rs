//! 서버로 내는 필터 (ADR 0071): 운영자가 색표와 목록을 올리고, 앱은 목록과 색표를 받는다.
mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::{AppState, ai::reports::admin_hash, filters::is_lut_png, router, storage::Storage};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::sync::Arc;
use tower::ServiceExt;

const ADMIN: &str = "admin-token-0123456789abcdef0123456789abcdef";

struct Env {
    app: Router,
    media: Arc<dyn Storage>,
}

async fn env() -> Env {
    let media = common::media();
    let app = router(AppState {
        db: common::fresh_db().await,
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: Some(admin_hash(ADMIN)),
        revenuecat: None,
        accounts: None,
        mailer: None,
        media: media.clone(),
    });
    Env { app, media }
}

struct Res {
    status: u16,
    head: axum::http::HeaderMap,
    body: Vec<u8>,
}

impl Res {
    fn json(&self) -> Value {
        serde_json::from_slice(&self.body).unwrap_or(Value::Null)
    }
    fn header(&self, k: &str) -> &str {
        self.head.get(k).map_or("", |v| v.to_str().unwrap())
    }
}

async fn send(
    env: &Env,
    method: &str,
    path: &str,
    head: &[(&str, &str)],
    body: Option<Value>,
) -> Res {
    send_raw(
        env,
        method,
        path,
        head,
        body.map(|b| ("application/json", b.to_string().into_bytes())),
    )
    .await
}

async fn send_raw(
    env: &Env,
    method: &str,
    path: &str,
    head: &[(&str, &str)],
    body: Option<(&str, Vec<u8>)>,
) -> Res {
    let mut req = Request::builder().method(method).uri(path);
    for (k, v) in head {
        req = req.header(*k, *v);
    }
    let req = match body {
        Some((kind, b)) => req.header("content-type", kind).body(Body::from(b)),
        None => req.body(Body::empty()),
    }
    .unwrap();
    let res = env.app.clone().oneshot(req).await.unwrap();
    let (parts, body) = res.into_parts();
    Res {
        status: parts.status.as_u16(),
        head: parts.headers,
        body: body.collect().await.unwrap().to_bytes().to_vec(),
    }
}

const AUTH: &str = "Bearer admin-token-0123456789abcdef0123456789abcdef";

/// 머리만 진짜인 33³ 16비트 색표 PNG. [n] 으로 내용을 다르게.
fn lut(n: u8) -> Vec<u8> {
    let mut b = b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR".to_vec();
    b.extend(1089u32.to_be_bytes());
    b.extend(33u32.to_be_bytes());
    b.extend([16, 2, 0, 0, 0]);
    b.extend([n; 40]);
    b
}

fn sha(b: &[u8]) -> String {
    hex::encode(Sha256::digest(b))
}

async fn put_lut(env: &Env, file: &str, body: Vec<u8>) -> Res {
    let path = format!("/v1/admin/luts/{file}");
    send_raw(
        env,
        "PUT",
        &path,
        &[("authorization", AUTH)],
        Some(("image/png", body)),
    )
    .await
}

async fn put_manifest(env: &Env, body: Value) -> Res {
    send(
        env,
        "PUT",
        "/v1/admin/filters",
        &[("authorization", AUTH)],
        Some(body),
    )
    .await
}

fn filter(id: &str, sha: &str) -> Value {
    json!({
        "id": id, "version": "1.0", "category": "season",
        "name": {"ko": "첫눈", "en": "First Snow"},
        "intensity": {"rear": 70}, "sha256": sha, "skin_protect": 40,
    })
}

#[test]
fn 색표_머리를_알아본다() {
    assert!(is_lut_png(&lut(1)));
    let mut wrong = lut(1);
    wrong[24] = 8;
    assert!(!is_lut_png(&wrong));
    assert!(!is_lut_png(b"\x89PNG"));
}

#[tokio::test]
async fn 올린_색표와_목록을_앱이_받는다() {
    let env = env().await;
    let r = send(&env, "GET", "/v1/filters", &[], None).await;
    assert_eq!(r.json(), json!({"version": 0, "filters": []}));

    let png = lut(1);
    let s = sha(&png);
    assert_eq!(
        put_lut(&env, &format!("{s}.png"), png.clone()).await.status,
        204
    );
    assert!(
        env.media
            .get(&format!("luts/{s}.png"))
            .await
            .unwrap()
            .is_some()
    );

    let body = json!({"version": 1, "filters": [filter("season_first_snow", &s)]});
    let r = put_manifest(&env, body.clone()).await;
    assert_eq!(r.status, 200, "{:?}", r.json());

    let r = send(&env, "GET", "/v1/filters", &[], None).await;
    assert_eq!(r.status, 200);
    assert_eq!(r.json(), body);
    assert_eq!(r.header("cache-control"), "public, max-age=300");
    let etag = r.header("etag").to_owned();
    let again = send(
        &env,
        "GET",
        "/v1/filters",
        &[("if-none-match", &etag)],
        None,
    )
    .await;
    assert_eq!(again.status, 304);

    let r = send(&env, "GET", &format!("/v1/luts/{s}.png"), &[], None).await;
    assert_eq!(r.status, 200);
    assert_eq!(r.body, png);
    assert_eq!(
        r.header("cache-control"),
        "public, max-age=31536000, immutable"
    );
    assert_eq!(
        send(&env, "GET", "/v1/luts/nope.png", &[], None)
            .await
            .status,
        404
    );
}

#[tokio::test]
async fn 틀린_색표는_받지_않는다() {
    let env = env().await;
    let png = lut(2);
    let s = sha(&png);
    // 이름의 지문과 내용이 다르다.
    let other = sha(&lut(3));
    assert_eq!(
        put_lut(&env, &format!("{other}.png"), png.clone())
            .await
            .status,
        400
    );
    // 색표 모양이 아니다.
    let mut flat = png.clone();
    flat[25] = 6;
    assert_eq!(
        put_lut(&env, &format!("{}.png", sha(&flat)), flat)
            .await
            .status,
        415
    );
    // 운영자 토큰이 없다.
    let r = send_raw(
        &env,
        "PUT",
        &format!("/v1/admin/luts/{s}.png"),
        &[],
        Some(("image/png", png)),
    )
    .await;
    assert_eq!(r.status, 401);
}

#[tokio::test]
async fn 목록은_번호가_늘고_낸_필터를_빼지_못한다() {
    let env = env().await;
    let png = lut(4);
    let s = sha(&png);
    put_lut(&env, &format!("{s}.png"), png).await;

    // 올리지 않은 색표를 가리키면 거절.
    let missing = json!({"version": 1, "filters": [filter("season_a", &sha(b"x"))]});
    assert_eq!(
        put_manifest(&env, missing).await.json()["error"]["code"],
        "lut_missing"
    );

    let v1 = json!({"version": 1, "filters": [filter("season_a", &s), filter("season_b", &s)]});
    assert_eq!(put_manifest(&env, v1.clone()).await.status, 200);
    // 같은 번호 다시 = 충돌.
    assert_eq!(put_manifest(&env, v1).await.status, 409);
    // 낸 필터를 빼면 거절 (숨김만 된다).
    let drop_b = json!({"version": 2, "filters": [filter("season_a", &s)]});
    assert_eq!(
        put_manifest(&env, drop_b).await.json()["error"]["code"],
        "filter_removed"
    );
    let mut hidden = filter("season_b", &s);
    hidden["hidden"] = json!(true);
    let v2 = json!({"version": 2, "filters": [filter("season_a", &s), hidden]});
    assert_eq!(put_manifest(&env, v2).await.status, 200);
    // id 겹침·이상한 id 는 거절.
    let dup = json!({"version": 3, "filters": [filter("season_a", &s), filter("season_a", &s), filter("season_b", &s)]});
    assert_eq!(
        put_manifest(&env, dup).await.json()["error"]["code"],
        "duplicate_filter"
    );
    let bad = json!({"version": 3, "filters": [filter("Season_A", &s)]});
    assert_eq!(put_manifest(&env, bad).await.status, 400);
    assert_eq!(
        send(&env, "GET", "/v1/filters", &[], None).await.json()["version"],
        2
    );
}
