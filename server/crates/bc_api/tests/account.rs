//! 계정 (ADR 0026): Google·Apple 로그인, 익명 크레딧 옮기기, 로그아웃, 계정 삭제, Apple 연결 끊기.
//! 가짜 Google·Apple 서버를 시험 안에 띄우고, 시험마다 새로 만든 RSA·EC 열쇠로 진짜 서명한 토큰을 쓴다.
mod common;

use aws_lc_rs::{
    encoding::AsDer,
    rsa::{KeyPair as RsaKeyPair, KeySize},
    signature::{ECDSA_P256_SHA256_FIXED_SIGNING, EcdsaKeyPair, KeyPair},
};
use axum::{
    Form, Json, Router,
    body::Body,
    extract::State,
    http::{Request, StatusCode},
    routing::{get, post},
};
use base64::{
    Engine,
    engine::general_purpose::{STANDARD, URL_SAFE_NO_PAD},
};
use bc_api::{
    AppState,
    account::{self, Accounts, Apple, AppleSettings, Google, Jwks, Kakao},
    password::Mailer,
    router,
};
use http_body_util::BodyExt;
use jsonwebtoken::{Algorithm, DecodingKey, EncodingKey, Header, Validation};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU16, Ordering},
    },
};
use tower::ServiceExt;
use uuid::Uuid;

const APPLE_CLIENT: &str = "com.example.beautychange";
const TEAM: &str = "TEAM123456";
const KEY_ID: &str = "KEYID12345";
const GOOGLE_AUDS: [&str; 2] = ["web-client.apps.googleusercontent.com", "ios-client"];
const KAKAO_KEY: &str = "kakao-native-app-key";

fn pem(label: &str, der: &[u8]) -> String {
    let b64 = STANDARD.encode(der);
    let body: Vec<&str> = b64
        .as_bytes()
        .chunks(64)
        .map(|c| std::str::from_utf8(c).unwrap())
        .collect();
    format!(
        "-----BEGIN {label}-----\n{}\n-----END {label}-----\n",
        body.join("\n")
    )
}

/// 시험용 RSA 서명 열쇠 (제공자 흉내) + 그 공개 키 JWK.
struct Signer {
    key: EncodingKey,
    jwk: Value,
}

fn rsa_signer(kid: &str) -> Signer {
    let kp = RsaKeyPair::generate(KeySize::Rsa2048).unwrap();
    let der = AsDer::<aws_lc_rs::encoding::Pkcs8V1Der>::as_der(&kp).unwrap();
    let key = EncodingKey::from_rsa_pem(pem("PRIVATE KEY", der.as_ref()).as_bytes()).unwrap();
    let public = kp.public_key();
    let jwk = json!({
        "kty": "RSA",
        "kid": kid,
        "alg": "RS256",
        "use": "sig",
        "n": URL_SAFE_NO_PAD.encode(public.modulus().big_endian_without_leading_zero()),
        "e": URL_SAFE_NO_PAD.encode(public.exponent().big_endian_without_leading_zero()),
    });
    Signer { key, jwk }
}

fn now() -> i64 {
    chrono::Utc::now().timestamp()
}

fn id_token(s: &Signer, kid: &str, iss: &str, aud: &str, sub: &str, exp: i64) -> String {
    let mut h = Header::new(Algorithm::RS256);
    h.kid = Some(kid.into());
    jsonwebtoken::encode(
        &h,
        &json!({ "iss": iss, "aud": aud, "sub": sub, "iat": now(), "exp": exp }),
        &s.key,
    )
    .unwrap()
}

/// 가짜 제공자: JWKS, Apple /auth/token·/auth/revoke.
#[derive(Default)]
struct Mock {
    jwks: Mutex<Value>,
    /// 코드 → (sub, aud). 한 번 쓰면 사라진다 (Apple 처럼 1회용).
    codes: Mutex<HashMap<String, (String, String)>>,
    revoked: Mutex<Vec<String>>,
    revoke_status: AtomicU16,
    secrets_ok: Mutex<Vec<bool>>,
    apple_ec_x: Mutex<String>,
    apple_ec_y: Mutex<String>,
    signer: Mutex<Option<Arc<Signer>>>,
    /// 보낸 메일 (Resend 흉내).
    mails: Mutex<Vec<Value>>,
    mail_down: AtomicBool,
}

async fn send_mail(
    State(m): State<Arc<Mock>>,
    Json(body): Json<Value>,
) -> Result<Json<Value>, StatusCode> {
    if m.mail_down.load(Ordering::SeqCst) {
        return Err(StatusCode::INTERNAL_SERVER_ERROR);
    }
    m.mails.lock().unwrap().push(body);
    Ok(Json(json!({ "id": "mail-1" })))
}

async fn jwks(State(m): State<Arc<Mock>>) -> Json<Value> {
    Json(m.jwks.lock().unwrap().clone())
}

/// 우리가 만든 client_secret 이 Apple 규칙대로인지(ES256, kid, iss=팀, sub=client_id, aud=apple) 검사해 둔다.
fn check_secret(m: &Mock, secret: &str) -> bool {
    let key = DecodingKey::from_ec_components(
        &m.apple_ec_x.lock().unwrap(),
        &m.apple_ec_y.lock().unwrap(),
    )
    .unwrap();
    let mut v = Validation::new(Algorithm::ES256);
    v.set_audience(&["https://appleid.apple.com"]);
    v.set_issuer(&[TEAM]);
    let Ok(header) = jsonwebtoken::decode_header(secret) else {
        return false;
    };
    let Ok(data) = jsonwebtoken::decode::<Value>(secret, &key, &v) else {
        return false;
    };
    header.kid.as_deref() == Some(KEY_ID)
        && data.claims["sub"] == APPLE_CLIENT
        && data.claims["exp"].as_i64().unwrap() - now() <= 15_777_000
}

async fn apple_token(
    State(m): State<Arc<Mock>>,
    Form(f): Form<HashMap<String, String>>,
) -> (StatusCode, Json<Value>) {
    let ok = f.get("client_id").map(String::as_str) == Some(APPLE_CLIENT)
        && f.get("grant_type").map(String::as_str) == Some("authorization_code")
        && check_secret(&m, f.get("client_secret").map_or("", String::as_str));
    m.secrets_ok.lock().unwrap().push(ok);
    let code = f.get("code").cloned().unwrap_or_default();
    let Some((sub, aud)) = m.codes.lock().unwrap().remove(&code) else {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": "invalid_grant" })),
        );
    };
    let signer = m.signer.lock().unwrap().clone().unwrap();
    let tok = id_token(
        &signer,
        "k1",
        "https://appleid.apple.com",
        &aud,
        &sub,
        now() + 600,
    );
    (
        StatusCode::OK,
        Json(json!({
            "access_token": "at", "token_type": "Bearer", "expires_in": 3600,
            "refresh_token": format!("rt-{sub}"), "id_token": tok
        })),
    )
}

async fn apple_revoke(
    State(m): State<Arc<Mock>>,
    Form(f): Form<HashMap<String, String>>,
) -> StatusCode {
    let status = StatusCode::from_u16(m.revoke_status.load(Ordering::SeqCst)).unwrap();
    if status.is_success()
        && f.get("token_type_hint").map(String::as_str) == Some("refresh_token")
        && check_secret(&m, f.get("client_secret").map_or("", String::as_str))
    {
        m.revoked
            .lock()
            .unwrap()
            .push(f.get("token").cloned().unwrap_or_default());
    }
    status
}

struct Env {
    app: Router,
    db: sqlx::PgPool,
    mock: Arc<Mock>,
    signer: Arc<Signer>,
    accounts: Arc<Accounts>,
}

async fn env_with(google: bool, apple: bool) -> Env {
    env_full(google, apple, 0).await
}

async fn env_full(google: bool, apple: bool, signup_credits: i64) -> Env {
    let db = common::fresh_db().await;
    let signer = Arc::new(rsa_signer("k1"));
    let ec = EcdsaKeyPair::generate(&ECDSA_P256_SHA256_FIXED_SIGNING).unwrap();
    let ec_pem = pem("PRIVATE KEY", ec.to_pkcs8v1().unwrap().as_ref());
    let point = ec.public_key().as_ref();
    let mock = Arc::new(Mock::default());
    *mock.jwks.lock().unwrap() = json!({ "keys": [signer.jwk.clone()] });
    *mock.apple_ec_x.lock().unwrap() = URL_SAFE_NO_PAD.encode(&point[1..33]);
    *mock.apple_ec_y.lock().unwrap() = URL_SAFE_NO_PAD.encode(&point[33..65]);
    *mock.signer.lock().unwrap() = Some(signer.clone());
    mock.revoke_status.store(200, Ordering::SeqCst);
    let provider = Router::new()
        .route("/certs", get(jwks))
        .route("/auth/keys", get(jwks))
        .route("/auth/token", post(apple_token))
        .route("/auth/revoke", post(apple_revoke))
        .route("/emails", post(send_mail))
        .with_state(mock.clone());
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let base = format!("http://{}", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, provider).await.unwrap() });
    let http = account::http_client().unwrap();
    let mut seal = [0u8; 32];
    getrandom::fill(&mut seal).unwrap();
    let accounts = Arc::new(Accounts {
        google: google.then(|| Google {
            client_ids: GOOGLE_AUDS.iter().map(|s| s.to_string()).collect(),
            jwks: Jwks::new(format!("{base}/certs"), http.clone()),
        }),
        apple: apple.then(|| {
            Apple::new(
                AppleSettings {
                    client_id: APPLE_CLIENT,
                    team_id: TEAM,
                    key_id: KEY_ID,
                    // .env 에 한 줄로 넣을 때처럼 \n 을 글자로 (서버가 풀어야 함)
                    private_key_pem: &ec_pem.replace('\n', "\\n"),
                    seal_key_b64: &STANDARD.encode(seal),
                    base: &base,
                },
                http.clone(),
            )
            .unwrap()
        }),
        kakao: google.then(|| Kakao {
            app_keys: vec![KAKAO_KEY.to_string()],
            jwks: Jwks::new(format!("{base}/certs"), http.clone()),
        }),
        signup_credits,
    });
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: (google || apple).then(|| accounts.clone()),
        media: common::media(),
        mailer: google.then(|| {
            Arc::new(Mailer {
                api_key: "re_test".into(),
                from: "뷰티체인지 <no-reply@example.com>".into(),
                base: base.clone(),
                http: http.clone(),
                code_key: vec![7; 32],
            })
        }),
    });
    Env {
        app,
        db,
        mock,
        signer,
        accounts,
    }
}

async fn env() -> Env {
    env_with(true, true).await
}

async fn call(
    env: &Env,
    method: &str,
    path: &str,
    token: Option<&str>,
    body: Value,
) -> (u16, Value) {
    let mut req = Request::builder()
        .method(method)
        .uri(path)
        .header("content-type", "application/json");
    if let Some(t) = token {
        req = req.header("authorization", format!("Bearer {t}"));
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

async fn device(env: &Env) -> String {
    let (s, b) = call(env, "POST", "/v1/devices", None, json!({})).await;
    assert_eq!(s, 201, "{b}");
    b["token"].as_str().unwrap().to_string()
}

async fn user_of(env: &Env, token: &str) -> Uuid {
    sqlx::query_scalar("SELECT user_id FROM devices WHERE token_hash = $1")
        .bind(bc_api::auth::hash(token))
        .fetch_one(&env.db)
        .await
        .unwrap()
}

async fn give(env: &Env, token: &str, n: i64) {
    let user = user_of(env, token).await;
    bc_api::credits::grant(
        &env.db,
        user,
        n,
        "test",
        None,
        &format!("t:{}", Uuid::now_v7()),
    )
    .await
    .unwrap();
}

fn google_token(env: &Env, sub: &str) -> String {
    id_token(
        &env.signer,
        "k1",
        "https://accounts.google.com",
        GOOGLE_AUDS[0],
        sub,
        now() + 600,
    )
}

async fn google_login(env: &Env, token: &str, sub: &str) -> (u16, Value) {
    let id = google_token(env, sub);
    call(
        env,
        "POST",
        "/v1/auth/google",
        Some(token),
        json!({ "id_token": id }),
    )
    .await
}

fn apple_code(env: &Env, sub: &str) -> String {
    let code = format!("code-{}", Uuid::now_v7());
    env.mock
        .codes
        .lock()
        .unwrap()
        .insert(code.clone(), (sub.into(), APPLE_CLIENT.into()));
    code
}

async fn apple_login(env: &Env, token: &str, code: &str) -> (u16, Value) {
    call(
        env,
        "POST",
        "/v1/auth/apple",
        Some(token),
        json!({ "authorization_code": code }),
    )
    .await
}

// ── Google ────────────────────────────────────────────────────

#[tokio::test]
async fn 익명_기기가_구글로_로그인하면_같은_사용자가_계정이_되고_크레딧이_그대로다() {
    let env = env().await;
    let t = device(&env).await;
    give(&env, &t, 7).await;
    let before = user_of(&env, &t).await;
    let (s, me) = call(&env, "GET", "/v1/me", Some(&t), Value::Null).await;
    assert_eq!(
        (s, me["account"].clone()),
        (200, Value::Null),
        "로그인 전엔 계정 없음"
    );

    let (s, b) = google_login(&env, &t, "g-1").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["account"]["provider"], "google");
    assert_eq!(
        b["user_id"],
        before.to_string(),
        "익명 줄이 그대로 계정이 됨"
    );
    assert_eq!(b["credits"], 7);
    let (_, me) = call(&env, "GET", "/v1/me", Some(&t), Value::Null).await;
    assert_eq!(me["account"]["provider"], "google");
}

#[tokio::test]
async fn 다른_기기에서_같은_구글_계정으로_로그인하면_그_계정에_붙고_익명_크레딧이_한_번만_옮겨진다()
{
    let env = env().await;
    let a = device(&env).await;
    give(&env, &a, 5).await;
    google_login(&env, &a, "g-same").await;
    let account = user_of(&env, &a).await;

    let b = device(&env).await;
    give(&env, &b, 3).await;
    let anon = user_of(&env, &b).await;
    let (s, body) = google_login(&env, &b, "g-same").await;
    assert_eq!(s, 200, "{body}");
    assert_eq!(body["user_id"], account.to_string());
    assert_eq!(body["credits"], 8, "5 + 익명 3");
    assert_eq!(user_of(&env, &b).await, account, "기기 b 가 계정을 가리킴");
    let deleted: bool =
        sqlx::query_scalar("SELECT deleted_at IS NOT NULL FROM users WHERE id = $1")
            .bind(anon)
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert!(deleted, "옮긴 익명 줄은 지운 표시");
    // 다시 로그인해도 두 번 옮기지 않는다
    let (_, again) = google_login(&env, &b, "g-same").await;
    assert_eq!(again["credits"], 8);
    let anon_left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta),0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(anon)
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(anon_left, 0, "원장으로 빠져나감 (지워진 게 아님)");
}

#[tokio::test]
async fn 같은_구글_계정으로_두_기기가_동시에_처음_로그인해도_계정은_하나다() {
    let env = env().await;
    let a = device(&env).await;
    let b = device(&env).await;
    let (ra, rb) = tokio::join!(
        google_login(&env, &a, "g-race"),
        google_login(&env, &b, "g-race")
    );
    assert_eq!((ra.0, rb.0), (200, 200), "{ra:?} {rb:?}");
    assert_eq!(ra.1["user_id"], rb.1["user_id"]);
    let n: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM identities WHERE provider = 'google' AND subject = 'g-race'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(n, 1);
}

#[tokio::test]
async fn 다른_기기가_같은_계정을_막_만든_순간에_로그인해도_그_계정에_붙는다() {
    let env = env().await;
    let t = device(&env).await;
    // 다른 기기의 첫 로그인이 아직 커밋 전: 우리 쪽 확인(SELECT)엔 안 보이고, 쓰기는 고유 제약에서 기다린다.
    let mut other = env.db.begin().await.unwrap();
    let theirs: Uuid = sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(&mut *other)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO identities (provider, subject, user_id) VALUES ('google', 'g-tight', $1)",
    )
    .bind(theirs)
    .execute(&mut *other)
    .await
    .unwrap();
    let login = {
        let id = google_token(&env, "g-tight");
        let app = env.app.clone();
        let t = t.clone();
        tokio::spawn(async move {
            let req = Request::post("/v1/auth/google")
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {t}"))
                .body(Body::from(json!({ "id_token": id }).to_string()))
                .unwrap();
            let res = app.oneshot(req).await.unwrap();
            let s = res.status().as_u16();
            let b = res.into_body().collect().await.unwrap().to_bytes();
            (
                s,
                serde_json::from_slice::<Value>(&b).unwrap_or(Value::Null),
            )
        })
    };
    tokio::time::sleep(std::time::Duration::from_millis(500)).await;
    other.commit().await.unwrap();
    let (s, b) = login.await.unwrap();
    assert_eq!(s, 200, "고유 제약에 걸려도 한 번 더 해서 붙어야 함: {b}");
    assert_eq!(b["user_id"], theirs.to_string());
}

#[tokio::test]
async fn 로그인한_기기로_처음_보는_다른_로그인을_하면_새_계정이_되고_원래_계정은_그대로다() {
    let env = env().await;
    let t = device(&env).await;
    give(&env, &t, 5).await;
    let (s, g) = google_login(&env, &t, "g-first").await;
    assert_eq!(s, 200);
    let code = apple_code(&env, "a-second");
    let (s, a) = apple_login(&env, &t, &code).await;
    assert_eq!(s, 200, "{a}");
    assert_ne!(g["user_id"], a["user_id"], "새 계정");
    assert_eq!(a["credits"], 0, "원래 계정 크레딧을 가져가지 않는다");
    let google_user: Uuid = g["user_id"].as_str().unwrap().parse().unwrap();
    let (providers, deleted): (Vec<String>, bool) = sqlx::query_as(
        "SELECT ARRAY(SELECT provider FROM identities WHERE user_id = $1),
                (SELECT deleted_at IS NOT NULL FROM users WHERE id = $1)",
    )
    .bind(google_user)
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(
        providers,
        vec!["google".to_string()],
        "원래 계정에 애플이 붙지 않는다"
    );
    assert!(!deleted, "원래 계정은 남는다");
    let left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta),0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(google_user)
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(left, 5);
}

#[tokio::test]
async fn 구글_토큰이_틀리면_로그인되지_않는다() {
    let env = env().await;
    let t = device(&env).await;
    let other = rsa_signer("k1");
    let cases = [
        ("다른 aud", id_token(&env.signer, "k1", "https://accounts.google.com", "someone-else", "g", now() + 600)),
        ("다른 발급자", id_token(&env.signer, "k1", "https://evil.example", GOOGLE_AUDS[0], "g", now() + 600)),
        ("만료", id_token(&env.signer, "k1", "accounts.google.com", GOOGLE_AUDS[0], "g", now() - 3600)),
        ("다른 열쇠로 서명", id_token(&other, "k1", "accounts.google.com", GOOGLE_AUDS[0], "g", now() + 600)),
        ("모르는 kid", id_token(&env.signer, "k9", "accounts.google.com", GOOGLE_AUDS[0], "g", now() + 600)),
        (
            "HS256 바꿔치기",
            jsonwebtoken::encode(
                &{
                    let mut h = Header::new(Algorithm::HS256);
                    h.kid = Some("k1".into());
                    h
                },
                &json!({"iss": "accounts.google.com", "aud": GOOGLE_AUDS[0], "sub": "g", "exp": now() + 600}),
                &EncodingKey::from_secret(b"guess").unwrap(),
            )
            .unwrap(),
        ),
        ("빈 값", String::new()),
    ];
    for (why, tok) in cases {
        let (s, b) = call(
            &env,
            "POST",
            "/v1/auth/google",
            Some(&t),
            json!({ "id_token": tok }),
        )
        .await;
        assert_eq!(
            (s, b["error"]["code"].as_str()),
            (401, Some("bad_login")),
            "{why}: {b}"
        );
    }
    // 두 번째 aud(iOS 클라이언트)는 받아 준다
    let ios = id_token(
        &env.signer,
        "k1",
        "accounts.google.com",
        GOOGLE_AUDS[1],
        "g-ios",
        now() + 600,
    );
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/google",
        Some(&t),
        json!({ "id_token": ios }),
    )
    .await;
    assert_eq!(s, 200);
    let (_, me) = call(&env, "GET", "/v1/me", Some(&t), Value::Null).await;
    assert_eq!(
        me["account"]["provider"], "google",
        "실패한 시도는 아무것도 안 바꿈"
    );
}

#[tokio::test]
async fn 로그인을_설정하지_않은_서버는_login_unavailable() {
    let env = env_with(false, false).await;
    let t = device(&env).await;
    let (s, b) = google_login(&env, &t, "g").await;
    assert_eq!(
        (s, b["error"]["code"].as_str()),
        (503, Some("login_unavailable"))
    );
    let (s, _) = apple_login(&env, &t, "x").await;
    assert_eq!(s, 503);
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/google",
        None,
        json!({"id_token": "x"}),
    )
    .await;
    assert_eq!(s, 401, "기기 토큰 없이는 안 됨");
}

// ── Apple ─────────────────────────────────────────────────────

#[tokio::test]
async fn 애플은_코드를_서버가_바꾸고_연결_토큰을_봉인해_둔다() {
    let env = env().await;
    let t = device(&env).await;
    let code = apple_code(&env, "a-1");
    let (s, b) = apple_login(&env, &t, &code).await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["account"]["provider"], "apple");
    assert_eq!(
        *env.mock.secrets_ok.lock().unwrap(),
        vec![true],
        "client_secret 이 Apple 규칙대로"
    );
    let user = user_of(&env, &t).await;
    let sealed: Vec<u8> = sqlx::query_scalar("SELECT sealed FROM apple_tokens WHERE user_id = $1")
        .bind(user)
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert!(
        !sealed.windows(4).any(|w| w == b"rt-a"),
        "refresh token 원문이 DB 에 없음"
    );
    // 같은 코드는 두 번 못 쓴다 (가로챈 코드 재사용 막힘)
    let t2 = device(&env).await;
    let (s, b) = apple_login(&env, &t2, &code).await;
    assert_eq!((s, b["error"]["code"].as_str()), (401, Some("bad_login")));
}

#[tokio::test]
async fn 애플이_다른_앱용_토큰을_주면_받지_않는다() {
    let env = env().await;
    let t = device(&env).await;
    env.mock
        .codes
        .lock()
        .unwrap()
        .insert("c-other".into(), ("a-x".into(), "com.other.app".into()));
    let (s, b) = apple_login(&env, &t, "c-other").await;
    assert_eq!((s, b["error"]["code"].as_str()), (401, Some("bad_login")));
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM identities WHERE provider = 'apple'")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(n, 0);
}

// ── 로그아웃·삭제 ──────────────────────────────────────────────

#[tokio::test]
async fn 로그아웃하면_그_기기만_끊기고_다시_로그인하면_같은_계정이다() {
    let env = env().await;
    let a = device(&env).await;
    let b = device(&env).await;
    google_login(&env, &a, "g-out").await;
    google_login(&env, &b, "g-out").await;
    let account = user_of(&env, &a).await;
    let (s, _) = call(&env, "POST", "/v1/auth/logout", Some(&a), Value::Null).await;
    assert_eq!(s, 204);
    let (s, _) = call(&env, "GET", "/v1/me", Some(&a), Value::Null).await;
    assert_eq!(s, 401, "로그아웃한 기기 토큰은 끝");
    let (s, _) = call(&env, "GET", "/v1/me", Some(&b), Value::Null).await;
    assert_eq!(s, 200, "다른 기기는 그대로");
    let c = device(&env).await;
    let (_, body) = google_login(&env, &c, "g-out").await;
    assert_eq!(body["user_id"], account.to_string());
}

#[tokio::test]
async fn 계정을_지우면_모든_기기가_끊기고_크레딧이_0_이되고_애플_연결을_끊는다() {
    let env = env().await;
    let a = device(&env).await;
    let b = device(&env).await;
    let code = apple_code(&env, "a-del");
    apple_login(&env, &a, &code).await;
    let code = apple_code(&env, "a-del");
    apple_login(&env, &b, &code).await;
    give(&env, &a, 9).await;
    let user = user_of(&env, &a).await;

    let (s, _) = call(&env, "DELETE", "/v1/me", Some(&a), Value::Null).await;
    assert_eq!(s, 204);
    for t in [&a, &b] {
        let (s, _) = call(&env, "GET", "/v1/me", Some(t), Value::Null).await;
        assert_eq!(s, 401, "모든 기기 로그아웃");
    }
    let (deleted, birth): (bool, Option<i32>) =
        sqlx::query_as("SELECT deleted_at IS NOT NULL, birth_year FROM users WHERE id = $1")
            .bind(user)
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert_eq!((deleted, birth), (true, None), "출생연도 지움");
    let ids: i64 = sqlx::query_scalar("SELECT count(*) FROM identities WHERE user_id = $1")
        .bind(user)
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(ids, 0, "로그인 식별값 지움");
    let left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta),0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(left, 0, "남은 크레딧 0 (원장 기록은 남음)");
    let tokens: i64 = sqlx::query_scalar("SELECT count(*) FROM apple_tokens")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(tokens, 0);

    let sent = account::work_outbox(&env.db, Some(&env.accounts))
        .await
        .unwrap();
    assert_eq!(sent, 1);
    assert_eq!(
        *env.mock.revoked.lock().unwrap(),
        vec!["rt-a-del".to_string()]
    );
    let (payload, sent_at): (Value, bool) = sqlx::query_as(
        "SELECT payload, sent_at IS NOT NULL FROM outbox WHERE topic = 'apple_revoke'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(
        (payload, sent_at),
        (json!({}), true),
        "보낸 뒤 봉인 토큰도 지움"
    );

    // 같은 Apple 계정으로 다시 오면 새 계정 (지운 계정이 되살아나지 않음)
    let c = device(&env).await;
    let code = apple_code(&env, "a-del");
    let (s, body) = apple_login(&env, &c, &code).await;
    assert_eq!(s, 200);
    assert_ne!(body["user_id"], user.to_string());
    assert_eq!(body["credits"], 0);
}

#[tokio::test]
async fn 애플_연결_끊기가_실패하면_나중에_다시_보낸다() {
    let env = env().await;
    let t = device(&env).await;
    let code = apple_code(&env, "a-retry");
    apple_login(&env, &t, &code).await;
    call(&env, "DELETE", "/v1/me", Some(&t), Value::Null).await;
    env.mock.revoke_status.store(500, Ordering::SeqCst);
    assert_eq!(
        account::work_outbox(&env.db, Some(&env.accounts))
            .await
            .unwrap(),
        0
    );
    let (attempts, later, kept): (i32, bool, bool) = sqlx::query_as(
        "SELECT attempts, next_at > now(), payload ? 'sealed' FROM outbox WHERE topic = 'apple_revoke'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(
        (attempts, later, kept),
        (1, true, true),
        "다음에 다시, 토큰은 아직 둠"
    );
    // 기다리는 동안은 안 보냄
    assert_eq!(
        account::work_outbox(&env.db, Some(&env.accounts))
            .await
            .unwrap(),
        0
    );
    sqlx::query("UPDATE outbox SET next_at = now()")
        .execute(&env.db)
        .await
        .unwrap();
    env.mock.revoke_status.store(200, Ordering::SeqCst);
    assert_eq!(
        account::work_outbox(&env.db, Some(&env.accounts))
            .await
            .unwrap(),
        1
    );
    assert_eq!(
        *env.mock.revoked.lock().unwrap(),
        vec!["rt-a-retry".to_string()]
    );
}

#[tokio::test]
async fn 애플_연결_끊기를_계속_실패하면_포기하고_토큰을_지운다() {
    let env = env().await;
    let t = device(&env).await;
    let code = apple_code(&env, "a-give-up");
    apple_login(&env, &t, &code).await;
    call(&env, "DELETE", "/v1/me", Some(&t), Value::Null).await;
    env.mock.revoke_status.store(500, Ordering::SeqCst);
    sqlx::query("UPDATE outbox SET attempts = $1")
        .bind(account::REVOKE_MAX_ATTEMPTS - 1)
        .execute(&env.db)
        .await
        .unwrap();
    account::work_outbox(&env.db, Some(&env.accounts))
        .await
        .unwrap();
    let (sent, payload, err): (bool, Value, String) = sqlx::query_as(
        "SELECT sent_at IS NOT NULL, payload, last_error FROM outbox WHERE topic = 'apple_revoke'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert!(
        sent && payload == json!({}) && err.starts_with("gave_up"),
        "{err}"
    );
}

// ── 카카오 ────────────────────────────────────────────────────

fn kakao_token(env: &Env, sub: &str, aud: &str) -> String {
    id_token(
        &env.signer,
        "k1",
        "https://kauth.kakao.com",
        aud,
        sub,
        now() + 600,
    )
}

#[tokio::test]
async fn 카카오_아이디_토큰으로_로그인하면_계정이_되고_다른_앱_토큰이나_다른_발급자는_거절한다() {
    let env = env().await;
    let t = device(&env).await;
    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/kakao",
        Some(&t),
        json!({ "id_token": kakao_token(&env, "12345", "other-app-key") }),
    )
    .await;
    assert_eq!(
        (s, b["error"]["code"].as_str()),
        (401, Some("bad_login")),
        "다른 앱 키"
    );
    // 앱 키는 맞는데 발급자가 카카오가 아님.
    let google_issued = id_token(
        &env.signer,
        "k1",
        "https://accounts.google.com",
        KAKAO_KEY,
        "12345",
        now() + 600,
    );
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/kakao",
        Some(&t),
        json!({ "id_token": google_issued }),
    )
    .await;
    assert_eq!(s, 401, "카카오가 아닌 발급자");

    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/kakao",
        Some(&t),
        json!({ "id_token": kakao_token(&env, "12345", KAKAO_KEY) }),
    )
    .await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["account"]["provider"], "kakao");
    let n: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM identities WHERE provider = 'kakao' AND subject = '12345'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(n, 1);
}

// ── 이메일+비밀번호 ────────────────────────────────────────────

async fn adult_device(env: &Env) -> String {
    let (s, b) = call(
        env,
        "POST",
        "/v1/devices",
        None,
        json!({ "birth_year": 2000 }),
    )
    .await;
    assert_eq!(s, 201, "{b}");
    b["token"].as_str().unwrap().to_string()
}

async fn signup(env: &Env, t: &str, email: &str, pw: &str) -> (u16, Value) {
    call(
        env,
        "POST",
        "/v1/auth/password/signup",
        Some(t),
        json!({ "email": email, "password": pw }),
    )
    .await
}

async fn pw_login(env: &Env, t: &str, email: &str, pw: &str) -> (u16, Value) {
    call(
        env,
        "POST",
        "/v1/auth/password/login",
        Some(t),
        json!({ "email": email, "password": pw }),
    )
    .await
}

#[tokio::test]
async fn 이메일로_가입하면_비밀번호는_argon2id_해시로만_남고_익명_크레딧이_그대로다() {
    let env = env().await;
    let t = adult_device(&env).await;
    give(&env, &t, 4).await;
    let before = user_of(&env, &t).await;
    let (s, b) = signup(&env, &t, " Yuna@Naver.com ", "blue-sky-2026").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["account"]["provider"], "password");
    assert_eq!(b["credits"], 4);
    assert_eq!(user_of(&env, &t).await, before, "익명 사용자가 그대로 계정");
    let (subject, hash): (String, String) = sqlx::query_as(
        "SELECT i.subject, p.hash FROM identities i JOIN passwords p USING (user_id)
         WHERE i.provider = 'password'",
    )
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(subject, "yuna@naver.com", "소문자로 정리");
    assert!(
        hash.starts_with("$argon2id$v=19$m=19456,t=2,p=1$"),
        "{hash}"
    );
    // 비밀번호는 원래 모양으로도, base64 로도 DB 어디에도 없다.
    let dump: String =
        sqlx::query_scalar("SELECT string_agg(row_to_json(p)::text, ' ') FROM passwords p")
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert!(!dump.contains("blue-sky-2026"));
    assert!(!dump.contains(&STANDARD.encode("blue-sky-2026")));
}

#[tokio::test]
async fn 같은_이메일로_또_가입하면_email_taken_이고_남의_계정에_붙지_않는다() {
    let env = env().await;
    let a = adult_device(&env).await;
    assert_eq!(signup(&env, &a, "a@b.com", "blue-sky-2026").await.0, 200);
    let b = adult_device(&env).await;
    let (s, body) = signup(&env, &b, "A@B.com", "other-pass-99").await;
    assert_eq!(
        (s, body["error"]["code"].as_str()),
        (409, Some("email_taken"))
    );
    assert_ne!(user_of(&env, &a).await, user_of(&env, &b).await);
}

#[tokio::test]
async fn 약한_비밀번호_이상한_이메일_만14세_미만은_가입을_받지_않는다() {
    let env = env().await;
    let t = adult_device(&env).await;
    for (email, pw, code) in [
        ("a@b.com", "short1", "password_too_short"),
        ("a@b.com", "password1", "password_too_common"),
        ("not-an-email", "blue-sky-2026", "bad_email"),
    ] {
        let (s, b) = signup(&env, &t, email, pw).await;
        assert_eq!(
            (s, b["error"]["code"].as_str()),
            (400, Some(code)),
            "{email} {pw}"
        );
    }
    let year = chrono::Datelike::year(&chrono::Utc::now());
    let (_, kid) = call(
        &env,
        "POST",
        "/v1/devices",
        None,
        json!({ "birth_year": year - 12 }),
    )
    .await;
    let kid = kid["token"].as_str().unwrap().to_string();
    let (s, b) = signup(&env, &kid, "kid@b.com", "blue-sky-2026").await;
    assert_eq!(
        (s, b["error"]["code"].as_str()),
        (403, Some("minor_restricted"))
    );
    let unknown = device(&env).await;
    let (s, _) = signup(&env, &unknown, "who@b.com", "blue-sky-2026").await;
    assert_eq!(s, 403, "출생연도를 모르면 받지 않는다");
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM passwords")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(n, 0);
}

#[tokio::test]
async fn 다른_기기에서_비밀번호로_로그인하면_그_계정에_붙고_틀리면_bad_login() {
    let env = env().await;
    let a = adult_device(&env).await;
    give(&env, &a, 3).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    let b = adult_device(&env).await;
    give(&env, &b, 2).await;
    let (s, body) = pw_login(&env, &b, "a@b.com", "wrong-pass-1").await;
    assert_eq!(
        (s, body["error"]["code"].as_str()),
        (401, Some("bad_login"))
    );
    let (s, body) = pw_login(&env, &b, "nobody@b.com", "blue-sky-2026").await;
    assert_eq!(
        (s, body["error"]["code"].as_str()),
        (401, Some("bad_login")),
        "없는 이메일도 같은 답"
    );
    let (s, body) = pw_login(&env, &b, "A@b.COM", "blue-sky-2026").await;
    assert_eq!(s, 200, "{body}");
    assert_eq!(user_of(&env, &b).await, user_of(&env, &a).await);
    assert_eq!(body["credits"], 5, "익명 크레딧 2 가 계정으로");
}

#[tokio::test]
async fn 같은_이메일로_5번_틀리면_맞는_비밀번호도_잠깐_막힌다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    let b = adult_device(&env).await;
    for _ in 0..5 {
        assert_eq!(pw_login(&env, &b, "a@b.com", "guess-pass-1").await.0, 401);
    }
    let (s, body) = pw_login(&env, &b, "a@b.com", "blue-sky-2026").await;
    assert_eq!(
        (s, body["error"]["code"].as_str()),
        (429, Some("too_many_attempts"))
    );
    // 15분이 지나면 풀린다.
    sqlx::query("UPDATE login_failures SET at = at - interval '16 minutes'")
        .execute(&env.db)
        .await
        .unwrap();
    assert_eq!(pw_login(&env, &b, "a@b.com", "blue-sky-2026").await.0, 200);
}

fn last_code(env: &Env) -> String {
    let mails = env.mock.mails.lock().unwrap();
    let text = mails.last().expect("메일")["text"]
        .as_str()
        .unwrap()
        .to_string();
    text.chars()
        .filter(|c| c.is_ascii_digit())
        .take(6)
        .collect()
}

#[tokio::test]
async fn 비밀번호_찾기_번호가_맞으면_바뀌고_다른_기기는_로그아웃된다() {
    let env = env().await;
    let (s, b) = call(&env, "GET", "/v1/auth/options", None, Value::Null).await;
    assert_eq!((s, b["password_reset"].as_bool()), (200, Some(true)));
    let a = adult_device(&env).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    let phone = adult_device(&env).await;
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(&phone),
        json!({ "email": "A@b.com" }),
    )
    .await;
    assert_eq!(s, 204);
    assert_eq!(env.mock.mails.lock().unwrap().len(), 1);
    let code = last_code(&env);
    let mac: Vec<u8> = sqlx::query_scalar("SELECT code_mac FROM password_resets")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert!(
        !String::from_utf8_lossy(&mac).contains(&code),
        "번호는 HMAC 만"
    );

    let finish = |code: String, pw: &'static str| json!({ "email": "a@b.com", "code": code, "new_password": pw });
    let wrong = if code == "000000" { "111111" } else { "000000" };
    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(&phone),
        finish(wrong.into(), "new-sky-2027"),
    )
    .await;
    assert_eq!((s, b["error"]["code"].as_str()), (400, Some("bad_code")));
    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(&phone),
        finish(code.clone(), "new-sky-2027"),
    )
    .await;
    assert_eq!(s, 200, "{b}");
    let (s, _) = call(&env, "GET", "/v1/me", Some(&a), Value::Null).await;
    assert_eq!(s, 401, "원래 기기는 로그아웃");
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(&phone),
        finish(code, "again-sky-2028"),
    )
    .await;
    assert_eq!(s, 400, "번호는 한 번만");
    let other = adult_device(&env).await;
    assert_eq!(
        pw_login(&env, &other, "a@b.com", "blue-sky-2026").await.0,
        401
    );
    assert_eq!(
        pw_login(&env, &other, "a@b.com", "new-sky-2027").await.0,
        200
    );
}

#[tokio::test]
async fn 비밀번호_찾기는_없는_이메일에도_같은_답이고_메일은_안_보내며_번호는_5번_틀리면_버린다() {
    let env = env().await;
    let t = adult_device(&env).await;
    let (s, _) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(&t),
        json!({ "email": "ghost@b.com" }),
    )
    .await;
    assert_eq!(s, 204);
    assert!(env.mock.mails.lock().unwrap().is_empty());

    signup(&env, &t, "a@b.com", "blue-sky-2026").await;
    let p = adult_device(&env).await;
    call(
        &env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(&p),
        json!({ "email": "a@b.com" }),
    )
    .await;
    call(
        &env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(&p),
        json!({ "email": "a@b.com" }),
    )
    .await;
    assert_eq!(
        env.mock.mails.lock().unwrap().len(),
        1,
        "1분 안엔 다시 안 보낸다"
    );
    let code = last_code(&env);
    let wrong = if code == "000000" { "111111" } else { "000000" };
    for _ in 0..5 {
        call(
            &env,
            "POST",
            "/v1/auth/password/reset/finish",
            Some(&p),
            json!({ "email": "a@b.com", "code": wrong, "new_password": "new-sky-2027" }),
        )
        .await;
    }
    let right = json!({ "email": "a@b.com", "code": code, "new_password": "new-sky-2027" });
    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(&p),
        right.clone(),
    )
    .await;
    assert_eq!(
        (s, b["error"]["code"].as_str()),
        (429, Some("too_many_attempts")),
        "{b}"
    );
    sqlx::query("UPDATE login_failures SET at = at - interval '16 minutes'")
        .execute(&env.db)
        .await
        .unwrap();
    let (s, b) = call(
        &env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(&p),
        right,
    )
    .await;
    assert_eq!(
        (s, b["error"]["code"].as_str()),
        (400, Some("code_expired")),
        "5번 틀린 번호는 버린다 {b}"
    );
}

#[tokio::test]
async fn 이메일_계정을_지우면_비밀번호와_찾기_번호도_지운다() {
    let env = env().await;
    let t = adult_device(&env).await;
    signup(&env, &t, "a@b.com", "blue-sky-2026").await;
    call(
        &env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(&t),
        json!({ "email": "a@b.com" }),
    )
    .await;
    let (s, _) = call(&env, "DELETE", "/v1/me", Some(&t), Value::Null).await;
    assert_eq!(s, 204);
    for table in ["passwords", "password_resets", "identities"] {
        let n: i64 =
            sqlx::query_scalar(sqlx::AssertSqlSafe(format!("SELECT count(*) FROM {table}")))
                .fetch_one(&env.db)
                .await
                .unwrap();
        assert_eq!(n, 0, "{table}");
    }
    let again = adult_device(&env).await;
    assert_eq!(
        signup(&env, &again, "a@b.com", "blue-sky-2026").await.0,
        200,
        "지운 이메일로 다시 가입"
    );
}

// ───────────── 가입 혜택 (BC_SIGNUP_CREDITS) ─────────────

#[tokio::test]
async fn 소셜로_처음_가입하면_혜택_크레딧을_한_번_받는다() {
    let env = env_full(true, true, 2).await;
    let t = device(&env).await;
    let (s, b) = google_login(&env, &t, "g-bonus").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["credits"], 2);
    // 같은 계정으로 다른 기기에서 로그인해도 또 주지 않는다.
    let t2 = device(&env).await;
    let (_, b2) = google_login(&env, &t2, "g-bonus").await;
    assert_eq!(b2["credits"], 2);
}

#[tokio::test]
async fn 계정을_지웠다_같은_로그인으로_다시_가입해도_혜택은_다시_안_준다() {
    let env = env_full(true, true, 2).await;
    let t = device(&env).await;
    google_login(&env, &t, "g-again").await;
    let (s, _) = call(&env, "DELETE", "/v1/me", Some(&t), Value::Null).await;
    assert_eq!(s, 204);
    let t2 = device(&env).await;
    let (s, b) = google_login(&env, &t2, "g-again").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["credits"], 0);
    // 다른 사람(다른 로그인)은 받는다.
    let t3 = device(&env).await;
    let (_, b3) = google_login(&env, &t3, "g-other").await;
    assert_eq!(b3["credits"], 2);
}

#[tokio::test]
async fn 이메일_가입은_혜택이_없다() {
    let env = env_full(true, true, 2).await;
    let t = adult_device(&env).await;
    let (s, b) = signup(&env, &t, "bonus@example.com", "벚꽃엔딩너무좋아").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(b["credits"], 0);
}

// ── 계정 돌보기 (ADR 0058) ────────────────────────────────────

async fn add_google(env: &Env, t: &str, sub: &str) -> (u16, Value) {
    let c = google_token(env, sub);
    call(
        env,
        "POST",
        "/v1/account/logins/google",
        Some(t),
        json!({ "credential": c }),
    )
    .await
}

fn providers(v: &Value) -> Vec<&str> {
    v["logins"]
        .as_array()
        .unwrap()
        .iter()
        .map(|l| l["provider"].as_str().unwrap())
        .collect()
}

#[tokio::test]
async fn 로그인_방법을_더하면_어느_쪽으로_들어와도_같은_계정이고_보이는_방식은_안_바뀐다() {
    let env = env().await;
    let a = adult_device(&env).await;
    assert_eq!(
        signup(&env, &a, "sodam@naver.com", "blue-sky-2026").await.0,
        200
    );
    let (s, b) = add_google(&env, &a, "g-1").await;
    assert_eq!(s, 200, "{b}");
    assert_eq!(providers(&b), ["password", "google"]);
    assert_eq!(b["logins"][0]["email"], "so***@naver.com");
    assert!(!b.to_string().contains("g-1"), "회사 번호는 안 나간다");
    // 두 번 눌러도 그대로.
    assert_eq!(add_google(&env, &a, "g-1").await.0, 200);
    let (_, me) = call(&env, "GET", "/v1/me", Some(&a), Value::Null).await;
    assert_eq!(me["account"]["provider"], "password");
    let b2 = device(&env).await;
    assert_eq!(google_login(&env, &b2, "g-1").await.0, 200);
    assert_eq!(user_of(&env, &a).await, user_of(&env, &b2).await);
}

#[tokio::test]
async fn 다른_계정에_붙은_로그인과_같은_회사의_둘째_계정은_더하지_않는다() {
    let env = env().await;
    let (a, b) = (device(&env).await, device(&env).await);
    google_login(&env, &a, "g-a").await;
    let code = apple_code(&env, "ap-b");
    apple_login(&env, &b, &code).await;
    let (s, e) = add_google(&env, &b, "g-a").await;
    assert_eq!((s, e["error"]["code"].as_str()), (409, Some("login_taken")));
    let (s, e) = add_google(&env, &a, "g-other").await;
    assert_eq!(
        (s, e["error"]["code"].as_str()),
        (409, Some("provider_linked"))
    );
    assert_ne!(user_of(&env, &a).await, user_of(&env, &b).await);
}

#[tokio::test]
async fn 로그인하지_않은_기기는_더하기도_보기도_안_되고_틀린_토큰은_거절한다() {
    let env = env().await;
    let t = device(&env).await;
    assert_eq!(add_google(&env, &t, "g-1").await.0, 403);
    assert_eq!(
        call(&env, "GET", "/v1/account", Some(&t), Value::Null)
            .await
            .0,
        403
    );
    google_login(&env, &t, "g-1").await;
    let bad = json!({ "credential": "x.y.z" });
    let (s, _) = call(
        &env,
        "POST",
        "/v1/account/logins/kakao",
        Some(&t),
        bad.clone(),
    )
    .await;
    assert_eq!(s, 401);
    let (s, _) = call(&env, "POST", "/v1/account/logins/naver", Some(&t), bad).await;
    assert_eq!(s, 404);
}

#[tokio::test]
async fn 마지막_로그인은_못_빼고_빼면_그_방법으로는_새_계정이_된다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "sodam@naver.com", "blue-sky-2026").await;
    let del = |p: &'static str| {
        let (env, a) = (&env, a.clone());
        async move {
            call(
                env,
                "DELETE",
                &format!("/v1/account/logins/{p}"),
                Some(&a),
                Value::Null,
            )
            .await
        }
    };
    let (s, e) = del("password").await;
    assert_eq!((s, e["error"]["code"].as_str()), (409, Some("last_login")));
    add_google(&env, &a, "g-1").await;
    let (s, b) = del("password").await;
    assert_eq!((s, providers(&b)), (200, vec!["google"]));
    assert_eq!(del("password").await.0, 200, "이미 없으면 그대로");
    let left: i64 = sqlx::query_scalar("SELECT count(*) FROM passwords")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(left, 0, "비밀번호 해시도 지운다");
    let other = device(&env).await;
    assert_eq!(
        pw_login(&env, &other, "sodam@naver.com", "blue-sky-2026")
            .await
            .0,
        401
    );
    assert_eq!(del("google").await.0, 409);
}

#[tokio::test]
async fn 두_방법을_동시에_빼도_하나는_남는다() {
    let env = env().await;
    let a = device(&env).await;
    google_login(&env, &a, "g-1").await;
    let code = apple_code(&env, "ap-1");
    let (s, _) = call(
        &env,
        "POST",
        "/v1/account/logins/apple",
        Some(&a),
        json!({ "credential": code }),
    )
    .await;
    assert_eq!(s, 200);
    // 다른 기기가 google 을 막 빼는 중(아직 안 끝남) → apple 빼기는 그게 끝나길 기다렸다가 거절해야 한다.
    let user = user_of(&env, &a).await;
    let mut tx = env.db.begin().await.unwrap();
    for q in [
        "SELECT 1 FROM users WHERE id = $1 FOR UPDATE",
        "DELETE FROM identities WHERE user_id = $1 AND provider = 'google'",
    ] {
        sqlx::query(q).bind(user).execute(&mut *tx).await.unwrap();
    }
    let (res, ()) = tokio::join!(
        call(
            &env,
            "DELETE",
            "/v1/account/logins/apple",
            Some(&a),
            Value::Null
        ),
        async {
            tokio::time::sleep(std::time::Duration::from_millis(300)).await;
            tx.commit().await.unwrap();
        }
    );
    assert_eq!(
        (res.0, res.1["error"]["code"].as_str()),
        (409, Some("last_login"))
    );
}

#[tokio::test]
async fn 애플_로그인을_빼면_애플_쪽_연결도_끊는다() {
    let env = env().await;
    let a = device(&env).await;
    google_login(&env, &a, "g-1").await;
    let code = apple_code(&env, "ap-1");
    call(
        &env,
        "POST",
        "/v1/account/logins/apple",
        Some(&a),
        json!({ "credential": code }),
    )
    .await;
    let (s, b) = call(
        &env,
        "DELETE",
        "/v1/account/logins/apple",
        Some(&a),
        Value::Null,
    )
    .await;
    assert_eq!((s, providers(&b)), (200, vec!["google"]));
    assert_eq!(
        account::work_outbox(&env.db, Some(&env.accounts))
            .await
            .unwrap(),
        1
    );
    assert_eq!(env.mock.revoked.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn 기기_목록에서_다른_기기를_끊고_남의_기기나_이_기기는_못_끊는다() {
    let env = env().await;
    let mut t = Vec::new();
    for p in ["ios", "android", "toaster"] {
        let (_, b) = call(&env, "POST", "/v1/devices", None, json!({ "platform": p })).await;
        t.push(b["token"].as_str().unwrap().to_string());
        google_login(&env, t.last().unwrap(), "g-1").await;
    }
    let stranger = device(&env).await;
    google_login(&env, &stranger, "g-2").await;
    let (_, b) = call(&env, "GET", "/v1/account", Some(&t[0]), Value::Null).await;
    let d = b["devices"].as_array().unwrap().clone();
    assert_eq!(d.len(), 3);
    assert_eq!(
        (&d[0]["current"], &d[0]["platform"]),
        (&json!(true), &json!("ios"))
    );
    assert_eq!(d[1]["platform"], Value::Null, "모르는 종류는 비운다");
    assert_eq!(d[2]["platform"], "android");
    let path = |id: &Value| format!("/v1/account/devices/{}", id.as_str().unwrap());
    // 남의 계정에서, 그리고 지금 기기 자신은 404.
    let (s, _) = call(
        &env,
        "DELETE",
        &path(&d[2]["id"]),
        Some(&stranger),
        Value::Null,
    )
    .await;
    assert_eq!(s, 404);
    let (s, _) = call(&env, "DELETE", &path(&d[0]["id"]), Some(&t[0]), Value::Null).await;
    assert_eq!(s, 404);
    let (s, b) = call(&env, "DELETE", &path(&d[2]["id"]), Some(&t[0]), Value::Null).await;
    assert_eq!((s, b["devices"].as_array().unwrap().len()), (200, 2));
    let (s, _) = call(&env, "GET", "/v1/me", Some(&t[1]), Value::Null).await;
    assert_eq!(s, 401);
    let (s, b) = call(
        &env,
        "DELETE",
        "/v1/account/devices",
        Some(&t[0]),
        Value::Null,
    )
    .await;
    assert_eq!((s, b["devices"].as_array().unwrap().len()), (200, 1));
    let (s, _) = call(&env, "GET", "/v1/me", Some(&t[2]), Value::Null).await;
    assert_eq!(s, 401);
    let (s, _) = call(&env, "GET", "/v1/me", Some(&stranger), Value::Null).await;
    assert_eq!(s, 200);
}

async fn change(env: &Env, t: &str, old: &str, new: &str) -> (u16, Value) {
    call(
        env,
        "POST",
        "/v1/auth/password/change",
        Some(t),
        json!({ "current_password": old, "new_password": new }),
    )
    .await
}

#[tokio::test]
async fn 비밀번호를_바꾸면_새_것만_되고_다른_기기는_로그아웃된다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "sodam@naver.com", "blue-sky-2026").await;
    let b = device(&env).await;
    pw_login(&env, &b, "sodam@naver.com", "blue-sky-2026").await;
    for (old, new, status, code) in [
        ("wrong-pass-1", "green-sea-2026", 401, "bad_login"),
        ("blue-sky-2026", "short", 400, "password_too_short"),
        ("blue-sky-2026", "password1", 400, "password_too_common"),
        ("blue-sky-2026", "blue-sky-2026", 400, "password_same"),
    ] {
        let (s, e) = change(&env, &a, old, new).await;
        assert_eq!((s, e["error"]["code"].as_str()), (status, Some(code)));
    }
    assert_eq!(
        change(&env, &a, "blue-sky-2026", "green-sea-2026").await.0,
        204
    );
    assert_eq!(
        call(&env, "GET", "/v1/me", Some(&a), Value::Null).await.0,
        200
    );
    assert_eq!(
        call(&env, "GET", "/v1/me", Some(&b), Value::Null).await.0,
        401
    );
    let c = device(&env).await;
    assert_eq!(
        pw_login(&env, &c, "sodam@naver.com", "blue-sky-2026")
            .await
            .0,
        401
    );
    assert_eq!(
        pw_login(&env, &c, "sodam@naver.com", "green-sea-2026")
            .await
            .0,
        200
    );
}

#[tokio::test]
async fn 지금_비밀번호를_다섯_번_틀리면_잠기고_회사_로그인만_쓰면_바꿀_비밀번호가_없다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "sodam@naver.com", "blue-sky-2026").await;
    for _ in 0..5 {
        assert_eq!(change(&env, &a, "nope-nope", "green-sea-2026").await.0, 401);
    }
    assert_eq!(
        change(&env, &a, "blue-sky-2026", "green-sea-2026").await.0,
        429
    );
    let g = device(&env).await;
    google_login(&env, &g, "g-1").await;
    let (s, e) = change(&env, &g, "x", "green-sea-2026").await;
    assert_eq!((s, e["error"]["code"].as_str()), (409, Some("no_password")));
}

// ───────────── 감사 2026-12-26 (ADR 0070) ─────────────

async fn ask_code(env: &Env, t: &str, email: &str) -> u16 {
    call(
        env,
        "POST",
        "/v1/auth/password/reset/start",
        Some(t),
        json!({ "email": email }),
    )
    .await
    .0
}

async fn use_code(env: &Env, t: &str, email: &str, code: &str, pw: &str) -> (u16, Value) {
    call(
        env,
        "POST",
        "/v1/auth/password/reset/finish",
        Some(t),
        json!({ "email": email, "code": code, "new_password": pw }),
    )
    .await
}

#[tokio::test]
async fn 남이_먼저_내_이메일로_가입해_붙여_둔_로그인은_내가_메일로_확인하면_떨어진다() {
    let env = env().await;
    let bad = adult_device(&env).await;
    signup(&env, &bad, "me@b.com", "attacker-pass-1").await;
    assert_eq!(add_google(&env, &bad, "g-bad").await.0, 200);
    let mine = adult_device(&env).await;
    ask_code(&env, &mine, "me@b.com").await;
    let (s, _) = use_code(&env, &mine, "me@b.com", &last_code(&env), "my-own-pass-2").await;
    assert_eq!(s, 200);
    let me = user_of(&env, &mine).await;
    let back = device(&env).await;
    google_login(&env, &back, "g-bad").await;
    assert_ne!(user_of(&env, &back).await, me, "붙여 둔 구글로 못 들어온다");

    // 확인한 뒤에 내가 붙인 것은 비밀번호를 또 찾아도 그대로다.
    assert_eq!(add_google(&env, &mine, "g-mine").await.0, 200);
    sqlx::query("DELETE FROM password_resets")
        .execute(&env.db)
        .await
        .unwrap();
    ask_code(&env, &mine, "me@b.com").await;
    let (s, _) = use_code(&env, &mine, "me@b.com", &last_code(&env), "my-own-pass-3").await;
    assert_eq!(s, 200);
    let again = device(&env).await;
    google_login(&env, &again, "g-mine").await;
    assert_eq!(user_of(&env, &again).await, me);
}

#[tokio::test]
async fn 남이_내_이메일을_두드려도_내_기기와_비밀번호_찾기는_막히지_않는다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    let bad = adult_device(&env).await;
    for _ in 0..6 {
        pw_login(&env, &bad, "a@b.com", "guess-pass-1").await;
    }
    let mine = adult_device(&env).await;
    assert_eq!(
        pw_login(&env, &mine, "a@b.com", "blue-sky-2026").await.0,
        200
    );
    // 기기를 바꿔 가며 두드리면 이메일 전체가 잠기지만, 메일 번호로는 언제든 들어온다.
    for _ in 0..4 {
        let d = adult_device(&env).await;
        for _ in 0..5 {
            pw_login(&env, &d, "a@b.com", "guess-pass-1").await;
        }
    }
    let new = adult_device(&env).await;
    assert_eq!(
        pw_login(&env, &new, "a@b.com", "blue-sky-2026").await.0,
        429
    );
    ask_code(&env, &new, "a@b.com").await;
    let (s, b) = use_code(&env, &new, "a@b.com", &last_code(&env), "new-sky-2027").await;
    assert_eq!(s, 200, "{b}");
    let next = adult_device(&env).await;
    assert_eq!(
        pw_login(&env, &next, "a@b.com", "new-sky-2027").await.0,
        200
    );
}

#[tokio::test]
async fn 한꺼번에_보내도_정한_횟수보다_많이_맞혀_볼_수_없다() {
    let env = env().await;
    // 겹치는 순간은 운이라 여러 판을 한다.
    for round in 0..12 {
        let bad = device(&env).await;
        let all = guesses(&env, &bad, &format!("a{round}@b.com"), 12).await;
        assert_eq!(all.iter().filter(|s| **s == 401).count(), 5, "{all:?}");
    }
}

async fn guesses(env: &Env, t: &str, email: &str, n: usize) -> Vec<u16> {
    let mut set = tokio::task::JoinSet::new();
    for _ in 0..n {
        let (app, t, email) = (env.app.clone(), t.to_string(), email.to_string());
        set.spawn(async move {
            let req = Request::post("/v1/auth/password/login")
                .header("content-type", "application/json")
                .header("authorization", format!("Bearer {t}"))
                .body(Body::from(
                    json!({ "email": email, "password": "guess-pass-1" }).to_string(),
                ))
                .unwrap();
            app.oneshot(req).await.unwrap().status().as_u16()
        });
    }
    set.join_all().await
}

#[tokio::test]
async fn 찾기_메일은_하루에_정한_만큼만_받고_없는_이메일도_똑같이_막힌다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    for email in ["a@b.com", "ghost@b.com"] {
        for _ in 0..20 {
            assert_eq!(ask_code(&env, &a, email).await, 204);
        }
        assert_eq!(ask_code(&env, &a, email).await, 429, "{email}");
    }
}

#[tokio::test]
async fn 메일을_못_보냈으면_바로_다시_받을_수_있다() {
    let env = env().await;
    let a = adult_device(&env).await;
    signup(&env, &a, "a@b.com", "blue-sky-2026").await;
    env.mock.mail_down.store(true, Ordering::SeqCst);
    assert_eq!(ask_code(&env, &a, "a@b.com").await, 503);
    env.mock.mail_down.store(false, Ordering::SeqCst);
    assert_eq!(ask_code(&env, &a, "a@b.com").await, 204);
    assert_eq!(env.mock.mails.lock().unwrap().len(), 1);
}
