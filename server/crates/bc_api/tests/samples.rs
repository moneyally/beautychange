//! 견본 사진 (ADR 0043): 운영자만 올리고, 앱은 목록과 파일을 받는다. 파일은 서버 디스크에.
mod common;

use axum::{Router, body::Body, http::Request};
use base64::{Engine, engine::general_purpose::STANDARD};
use bc_api::{AppState, ai::reports::admin_hash, router, samples::webp_size, storage::Storage};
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

/// 크기만 진짜인 무손실 WebP 머리 (서버는 그림을 풀지 않는다). [n] 으로 내용을 다르게.
fn webp(w: u32, h: u32, n: u8) -> Vec<u8> {
    let bits = (w - 1) | (h - 1) << 14;
    let mut b = b"RIFF\x20\0\0\0WEBPVP8L\x10\0\0\0\x2F".to_vec();
    b.extend(bits.to_le_bytes());
    b.extend([n; 12]);
    b
}

fn sample(image: &[u8]) -> Value {
    json!({
        "image": STANDARD.encode(image), "tags": ["mood"], "filters": ["film_warm"],
        "license": "cc0", "source_url": "https://commons.wikimedia.org/wiki/File:A.jpg", "author": "A",
    })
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
    let mut req = Request::builder().method(method).uri(path);
    for (k, v) in head {
        req = req.header(*k, *v);
    }
    let req = match body {
        Some(b) => req
            .header("content-type", "application/json")
            .body(Body::from(b.to_string())),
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

async fn put(env: &Env, id: &str, body: Value) -> Res {
    let auth = format!("Bearer {ADMIN}");
    let path = format!("/v1/admin/samples/{id}");
    send(env, "PUT", &path, &[("authorization", &auth)], Some(body)).await
}

#[tokio::test]
async fn 올린_견본을_목록과_파일로_받는다() {
    let env = env().await;
    let img = webp(360, 480, 1);
    let sha = hex::encode(Sha256::digest(&img));
    let r = put(&env, "cafe_hand", sample(&img)).await;
    assert_eq!(r.status, 200);
    assert_eq!(r.json()["sha256"], sha);

    let r = send(&env, "GET", "/v1/samples", &[], None).await;
    assert_eq!(r.status, 200);
    assert_eq!(r.header("cache-control"), "public, max-age=300");
    assert_eq!(
        r.json()["items"],
        json!([{
            "id": "cafe_hand", "sha256": sha, "width": 360, "height": 480,
            "tags": ["mood"], "filters": ["film_warm"], "person": null,
        }])
    );
    let etag = r.header("etag").to_owned();
    let again = send(
        &env,
        "GET",
        "/v1/samples",
        &[("if-none-match", &etag)],
        None,
    )
    .await;
    assert_eq!((again.status, again.body.len()), (304, 0));

    let path = format!("/v1/media/{sha}.webp");
    let f = send(&env, "GET", &path, &[], None).await;
    assert_eq!((f.status, &f.body), (200, &img));
    assert_eq!(f.header("content-type"), "image/webp");
    assert_eq!(
        f.header("cache-control"),
        "public, max-age=31536000, immutable"
    );
}

#[tokio::test]
async fn 바꾸거나_지우면_안_쓰는_파일만_디스크에서_사라진다() {
    let env = env().await;
    let (a, b) = (webp(10, 10, 1), webp(10, 10, 2));
    let key = |i: &[u8]| format!("media/{}.webp", hex::encode(Sha256::digest(i)));
    put(&env, "one", sample(&a)).await;
    put(&env, "two", sample(&a)).await;
    put(&env, "one", sample(&b)).await;
    assert!(
        env.media.get(&key(&a)).await.unwrap().is_some(),
        "two 가 아직 쓴다"
    );
    let auth = format!("Bearer {ADMIN}");
    for _ in 0..2 {
        let r = send(
            &env,
            "DELETE",
            "/v1/admin/samples/two",
            &[("authorization", &auth)],
            None,
        )
        .await;
        assert_eq!(r.status, 204);
    }
    assert!(env.media.get(&key(&a)).await.unwrap().is_none());
    assert!(env.media.get(&key(&b)).await.unwrap().is_some());
}

#[tokio::test]
async fn 운영자만_올리고_출처_허락_형식을_지킨다() {
    let env = env().await;
    let img = webp(10, 10, 1);
    let no = send(&env, "PUT", "/v1/admin/samples/a", &[], Some(sample(&img))).await;
    assert_eq!(no.status, 401);

    let with = |k: &str, v: Value| {
        let mut s = sample(&img);
        s[k] = v;
        s
    };
    for (id, body) in [
        ("Bad-Id", sample(&img)),
        ("a", with("license", json!("pexels"))),
        ("a", with("source_url", Value::Null)),
        ("a", with("source_url", json!("http://x"))),
        ("a", with("tags", json!(["사람"]))),
        ("a", with("image", json!("%%"))),
    ] {
        let r = put(&env, id, body.clone()).await;
        assert_eq!(r.status, 400, "{id} {body}");
    }
    assert_eq!(
        put(
            &env,
            "a",
            sample(b"\x89PNG\r\n\x1a\n0000000000000000000000")
        )
        .await
        .status,
        415
    );
    let mut big = webp(10, 10, 1);
    big.resize(bc_api::samples::MAX_BYTES + 1, 0);
    assert_eq!(put(&env, "a", sample(&big)).await.status, 413);
    let list = send(&env, "GET", "/v1/samples", &[], None).await;
    assert_eq!(list.json()["items"], json!([]));

    // 우리가 만든 사진은 출처 주소가 없어도 된다.
    let mut own = with("license", json!("own"));
    own["source_url"] = Value::Null;
    assert_eq!(put(&env, "a", own).await.status, 200);
}

#[tokio::test]
async fn 파일_경로로는_견본만_나간다() {
    let env = env().await;
    env.media.put("ai/x/in_0.png", b"secret").await.unwrap();
    for p in [
        "..%2Fai%2Fx%2Fin_0.png",
        "ai%2Fx%2Fin_0.png",
        "in_0.png",
        "zz.webp",
    ] {
        let r = send(&env, "GET", &format!("/v1/media/{p}"), &[], None).await;
        assert_eq!(r.status, 404, "{p}");
    }
    let none = format!("/v1/media/{}.webp", "a".repeat(64));
    assert_eq!(send(&env, "GET", &none, &[], None).await.status, 404);
}

#[test]
fn webp_크기를_읽고_위치정보가_든_파일은_거절한다() {
    assert_eq!(webp_size(&webp(360, 480, 0)), Some((360, 480)));
    let mut x = b"RIFF\x20\0\0\0WEBPVP8X\x0A\0\0\0\0\0\0\0".to_vec();
    x.extend([0x67, 1, 0, 0xDF, 1, 0]);
    x.extend([0; 8]);
    assert_eq!(webp_size(&x), Some((360, 480)));
    x[20] = 0x08;
    assert_eq!(webp_size(&x), None, "EXIF");
    x[20] = 0x04;
    assert_eq!(webp_size(&x), None, "XMP");
    assert_eq!(webp_size(b"RIFF"), None);
}
