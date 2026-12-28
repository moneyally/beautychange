//! 계정 (ADR 0026·0027): Google·Apple·카카오 로그인, 로그아웃, 계정 삭제, Apple 연결 끊기.
//! 이메일+비밀번호는 password.rs.
//!
//! - 계정 = `users` 줄 하나. 로그인 방법은 `identities`(회사, 사용자 번호) 줄로 따로 붙는다 (ADR 0027).
//!   회원가입 = 처음 로그인. 이메일·이름·사진은 받지 않는다(개인정보 처리방침).
//! - 기기(`devices`)는 사용자 하나를 가리킨다. 로그인하면 이 기기가 그 계정을 가리키게 바꾼다.
//!   로그인 전 익명 사용자의 크레딧은 원장으로 계정에 옮긴다 (한 번만, idem).
//! - Google: 앱이 받은 ID 토큰을 Google 공개 키(JWKS)로 검사한다. aud 는 우리 클라이언트 ID 목록 안.
//! - Apple: 앱이 받은 1회용 인가 코드(5분)를 서버가 Apple 에 직접 바꾼다 → 받은 ID 토큰을 Apple 공개 키로 검사.
//!   코드는 한 번만 쓸 수 있어서 남이 가로챈 토큰을 다시 써도 로그인이 안 된다.
//!   함께 받은 refresh token 은 봉인해 두었다가 계정 삭제 때 `/auth/revoke` 로 연결을 끊는다(Apple 권고).
//! - 계정 삭제: 식별값·출생연도·기기 지움, 남은 크레딧 0, 처리 중 AI 사진은 바로 지움 표시,
//!   결제·원장·신고 기록은 법정 보관(docs/legal/account_deletion_ko.md). Apple 연결 끊기는 outbox 로 재시도.

use crate::{
    AppState,
    auth::{AuthDevice, AuthUser},
    credits,
    error::ApiError,
};
use aes_gcm::{
    Aes256Gcm, KeyInit, Nonce,
    aead::{Aead, Payload},
};
use axum::{Json, extract::State, http::StatusCode, response::IntoResponse};
use base64::{Engine, engine::general_purpose::STANDARD};
use jsonwebtoken::{
    Algorithm, DecodingKey, EncodingKey, Header, Validation, decode, decode_header, encode,
    jwk::JwkSet,
};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use sqlx::{PgConnection, PgPool};
use std::time::{Duration, Instant};
use uuid::Uuid;

pub const GOOGLE_JWKS: &str = "https://www.googleapis.com/oauth2/v3/certs";
pub const GOOGLE_ISSUERS: [&str; 2] = ["accounts.google.com", "https://accounts.google.com"];
pub const APPLE_BASE: &str = "https://appleid.apple.com";
pub const APPLE_ISSUER: &str = "https://appleid.apple.com";
/// 카카오 OpenID Connect (https://kauth.kakao.com/.well-known/openid-configuration).
pub const KAKAO_JWKS: &str = "https://kauth.kakao.com/.well-known/jwks.json";
pub const KAKAO_ISSUER: &str = "https://kauth.kakao.com";
/// 공개 키를 다시 받는 간격. 모르는 kid 가 오면 1분에 한 번까지 일찍 다시 받는다 (키 교체 대비, 남용 방지).
const JWKS_TTL: Duration = Duration::from_secs(3600);
const JWKS_RETRY: Duration = Duration::from_secs(60);
/// Apple 연결 끊기를 포기하기 전까지 시도 횟수 (뒤로 갈수록 간격이 길어져 며칠에 걸침).
pub const REVOKE_MAX_ATTEMPTS: i32 = 30;
const OUTBOX_APPLE_REVOKE: &str = "apple_revoke";

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Provider {
    Google,
    Apple,
    Kakao,
    /// 이메일+비밀번호 (password.rs). subject = 소문자 이메일.
    Password,
}

impl Provider {
    /// `identities.provider` 에 들어가는 이름.
    pub fn as_str(self) -> &'static str {
        match self {
            Provider::Google => "google",
            Provider::Apple => "apple",
            Provider::Kakao => "kakao",
            Provider::Password => "password",
        }
    }
}

/// 공개 키 묶음(JWKS) 캐시.
pub struct Jwks {
    url: String,
    http: reqwest::Client,
    cache: tokio::sync::Mutex<(Option<JwkSet>, Option<Instant>)>,
}

impl Jwks {
    pub fn new(url: impl Into<String>, http: reqwest::Client) -> Self {
        Self {
            url: url.into(),
            http,
            cache: tokio::sync::Mutex::new((None, None)),
        }
    }

    async fn key(&self, kid: &str) -> Result<DecodingKey, ApiError> {
        let mut c = self.cache.lock().await;
        let fresh = c.1.is_some_and(|t| t.elapsed() < JWKS_TTL);
        if fresh && let Some(k) = c.0.as_ref().and_then(|s| s.find(kid)) {
            return DecodingKey::from_jwk(k).map_err(|_| ApiError::BadLogin);
        }
        // 오래됐거나, 새 kid 인데 마지막으로 받은 지 1분이 지났으면 다시 받는다.
        if !fresh || c.1.is_none_or(|t| t.elapsed() >= JWKS_RETRY) {
            let set: JwkSet = self
                .http
                .get(&self.url)
                .send()
                .await
                .and_then(|r| r.error_for_status())
                .map_err(|e| {
                    tracing::warn!(error = %e, "로그인 공개 키를 못 받음");
                    ApiError::LoginUnavailable
                })?
                .json()
                .await
                .map_err(|_| ApiError::LoginUnavailable)?;
            *c = (Some(set), Some(Instant::now()));
        }
        let k =
            c.0.as_ref()
                .and_then(|s| s.find(kid))
                .ok_or(ApiError::BadLogin)?;
        DecodingKey::from_jwk(k).map_err(|_| ApiError::BadLogin)
    }
}

#[derive(Deserialize)]
struct IdClaims {
    sub: String,
}

/// RS256 ID 토큰 검사 → `sub`. 서명·만료·발급자·대상(aud)을 모두 본다.
async fn verify_id_token(
    jwks: &Jwks,
    token: &str,
    issuers: &[&str],
    audiences: &[String],
) -> Result<String, ApiError> {
    if token.is_empty() || token.len() > 8192 {
        return Err(ApiError::BadLogin);
    }
    let header = decode_header(token).map_err(|_| ApiError::BadLogin)?;
    // 두 제공자 모두 RS256 만 쓴다 (OIDC 설정 문서). 다른 알고리즘은 받지 않는다 (alg 바꿔치기 방지).
    if header.alg != Algorithm::RS256 {
        return Err(ApiError::BadLogin);
    }
    let kid = header.kid.ok_or(ApiError::BadLogin)?;
    let key = jwks.key(&kid).await?;
    let mut v = Validation::new(Algorithm::RS256);
    v.set_issuer(issuers);
    v.set_audience(audiences);
    v.set_required_spec_claims(&["exp", "iss", "aud", "sub"]);
    let data = decode::<IdClaims>(token, &key, &v).map_err(|_| ApiError::BadLogin)?;
    let sub = data.claims.sub;
    if sub.is_empty() || sub.len() > 255 {
        return Err(ApiError::BadLogin);
    }
    Ok(sub)
}

pub struct Google {
    /// 받아 줄 aud (앱이 쓰는 클라이언트 ID 전부: 웹·Android·iOS).
    pub client_ids: Vec<String>,
    pub jwks: Jwks,
}

/// 카카오: 앱이 받은 ID 토큰(OpenID Connect)을 카카오 공개 키로 검사한다. aud = 우리 앱 키.
pub struct Kakao {
    pub app_keys: Vec<String>,
    pub jwks: Jwks,
}

pub struct Apple {
    pub client_id: String,
    team_id: String,
    key_id: String,
    key: EncodingKey,
    base: String,
    http: reqwest::Client,
    jwks: Jwks,
    cipher: Aes256Gcm,
}

pub struct AppleSettings<'a> {
    /// 앱 번들 ID (네이티브 iOS 로그인의 client_id).
    pub client_id: &'a str,
    pub team_id: &'a str,
    pub key_id: &'a str,
    /// .p8 비밀 키 (PKCS#8 PEM).
    pub private_key_pem: &'a str,
    /// refresh token 봉인 키 (base64 32바이트, BC_STORAGE_KEY).
    pub seal_key_b64: &'a str,
    /// 시험에서만 바꾼다. 기본 https://appleid.apple.com
    pub base: &'a str,
}

#[derive(Serialize)]
struct ClientSecret<'a> {
    iss: &'a str,
    iat: i64,
    exp: i64,
    aud: &'a str,
    sub: &'a str,
}

#[derive(Deserialize)]
struct AppleTokenResponse {
    id_token: String,
    refresh_token: Option<String>,
}

impl Apple {
    pub fn new(s: AppleSettings<'_>, http: reqwest::Client) -> anyhow::Result<Self> {
        let pem = s.private_key_pem.replace("\\n", "\n");
        let key = EncodingKey::from_ec_pem(pem.as_bytes())
            .map_err(|_| anyhow::anyhow!("BC_APPLE_PRIVATE_KEY 가 PKCS#8 EC PEM 이 아니에요"))?;
        let seal = STANDARD
            .decode(s.seal_key_b64.trim())
            .map_err(|_| anyhow::anyhow!("봉인 키가 base64 가 아니에요"))?;
        anyhow::ensure!(seal.len() == 32, "봉인 키는 32바이트여야 해요");
        let base = s.base.trim_end_matches('/').to_string();
        Ok(Self {
            client_id: s.client_id.to_string(),
            team_id: s.team_id.to_string(),
            key_id: s.key_id.to_string(),
            key,
            jwks: Jwks::new(format!("{base}/auth/keys"), http.clone()),
            base,
            http,
            cipher: Aes256Gcm::new_from_slice(&seal).map_err(|_| anyhow::anyhow!("키 길이"))?,
        })
    }

    /// Apple REST 호출용 client_secret (ES256, 5분짜리 — 6개월 상한보다 훨씬 짧게).
    fn client_secret(&self) -> Result<String, ApiError> {
        let now = chrono::Utc::now().timestamp();
        let mut header = Header::new(Algorithm::ES256);
        header.kid = Some(self.key_id.clone());
        encode(
            &header,
            &ClientSecret {
                iss: &self.team_id,
                iat: now,
                exp: now + 300,
                aud: APPLE_ISSUER,
                sub: &self.client_id,
            },
            &self.key,
        )
        .map_err(|e| ApiError::Internal(anyhow::anyhow!("client_secret: {e}")))
    }

    /// 인가 코드 → (sub, refresh token). 틀린·쓴·만료된 코드는 BadLogin, Apple 에 못 닿으면 LoginUnavailable.
    async fn exchange(&self, code: &str) -> Result<(String, Option<String>), ApiError> {
        let res = self
            .http
            .post(format!("{}/auth/token", self.base))
            .form(&[
                ("client_id", self.client_id.as_str()),
                ("client_secret", self.client_secret()?.as_str()),
                ("code", code),
                ("grant_type", "authorization_code"),
            ])
            .send()
            .await
            .map_err(|e| {
                tracing::warn!(error = %e, "Apple 에 못 닿음");
                ApiError::LoginUnavailable
            })?;
        if res.status() == reqwest::StatusCode::BAD_REQUEST {
            return Err(ApiError::BadLogin);
        }
        if !res.status().is_success() {
            tracing::warn!(status = %res.status(), "Apple 코드 교환 실패");
            return Err(ApiError::LoginUnavailable);
        }
        let body: AppleTokenResponse = res.json().await.map_err(|_| ApiError::LoginUnavailable)?;
        let sub = verify_id_token(
            &self.jwks,
            &body.id_token,
            &[APPLE_ISSUER],
            std::slice::from_ref(&self.client_id),
        )
        .await?;
        Ok((sub, body.refresh_token.filter(|t| !t.is_empty())))
    }

    /// refresh token 연결 끊기. Apple 은 이미 무효인 토큰에도 200 을 준다.
    pub async fn revoke(&self, refresh_token: &str) -> anyhow::Result<()> {
        let secret = self
            .client_secret()
            .map_err(|e| anyhow::anyhow!("client_secret: {e}"))?;
        let res = self
            .http
            .post(format!("{}/auth/revoke", self.base))
            .form(&[
                ("client_id", self.client_id.as_str()),
                ("client_secret", secret.as_str()),
                ("token", refresh_token),
                ("token_type_hint", "refresh_token"),
            ])
            .send()
            .await?;
        anyhow::ensure!(res.status().is_success(), "revoke HTTP {}", res.status());
        Ok(())
    }

    /// 봉인 = 12바이트 nonce + AES-256-GCM (사용자 id 를 AAD 로 — 다른 사람 줄로 옮기면 안 풀림).
    fn seal(&self, user: Uuid, plain: &str) -> anyhow::Result<Vec<u8>> {
        let mut nonce = [0u8; 12];
        getrandom::fill(&mut nonce).map_err(|e| anyhow::anyhow!("난수: {e}"))?;
        let aad = format!("apple-refresh:{user}");
        let ct = self
            .cipher
            .encrypt(
                &Nonce::from(nonce),
                Payload {
                    msg: plain.as_bytes(),
                    aad: aad.as_bytes(),
                },
            )
            .map_err(|_| anyhow::anyhow!("봉인 실패"))?;
        Ok([nonce.as_slice(), &ct].concat())
    }

    fn open(&self, user: Uuid, sealed: &[u8]) -> anyhow::Result<String> {
        anyhow::ensure!(sealed.len() > 12, "봉인 값이 짧아요");
        let nonce: [u8; 12] = sealed[..12].try_into()?;
        let aad = format!("apple-refresh:{user}");
        let plain = self
            .cipher
            .decrypt(
                &Nonce::from(nonce),
                Payload {
                    msg: &sealed[12..],
                    aad: aad.as_bytes(),
                },
            )
            .map_err(|_| anyhow::anyhow!("봉인 풀기 실패"))?;
        Ok(String::from_utf8(plain)?)
    }
}

/// 이 서버의 로그인 방식들. 둘 다 없으면 AppState.accounts = None.
#[derive(Default)]
pub struct Accounts {
    pub google: Option<Google>,
    pub apple: Option<Apple>,
    pub kakao: Option<Kakao>,
    /// Apple·Google·카카오로 처음 가입하면 한 번 주는 크레딧 (BC_SIGNUP_CREDITS, 기본 0).
    pub signup_credits: i64,
}

/// TLS 는 OpenAI 통신과 같은 설정 (양자내성 하이브리드 키 교환 우선).
pub fn http_client() -> anyhow::Result<reqwest::Client> {
    Ok(reqwest::Client::builder()
        .use_preconfigured_tls(crate::ai::crypto::tls_client_config()?)
        .timeout(Duration::from_secs(15))
        .build()?)
}

// ── 연결: 이 기기를 sub 계정에 묶는다 ─────────────────────────────

pub(crate) fn is_unique_violation(e: &sqlx::Error) -> bool {
    e.as_database_error()
        .and_then(|d| d.code())
        .is_some_and(|c| c == "23505")
}

/// 같은 sub 로 두 기기가 동시에 처음 로그인하면 한쪽은 고유 제약에 걸린다 → 한 번 더 하면 '이미 있는 계정'으로 붙는다.
pub(crate) async fn link(
    db: &PgPool,
    current: Uuid,
    token_hash: &[u8],
    provider: Provider,
    sub: &str,
    signup_credits: i64,
) -> Result<Uuid, ApiError> {
    for attempt in 0..2 {
        let mut tx = db.begin().await?;
        match link_tx(&mut tx, current, token_hash, provider, sub, signup_credits).await {
            Ok(user) => {
                tx.commit().await?;
                return Ok(user);
            }
            Err(e) if attempt == 0 && is_unique_violation(&e) => continue,
            Err(e) => return Err(e.into()),
        }
    }
    Err(ApiError::LoginUnavailable)
}

async fn link_tx(
    tx: &mut PgConnection,
    current: Uuid,
    token_hash: &[u8],
    provider: Provider,
    sub: &str,
    signup_credits: i64,
) -> Result<Uuid, sqlx::Error> {
    // 지금 기기의 사용자를 잠가 동시 로그인·삭제와 겹치지 않게 한 뒤, 익명인지(로그인 방법이 하나도 없는지) 본다.
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(current)
        .execute(&mut *tx)
        .await?;
    let anonymous: bool =
        sqlx::query_scalar("SELECT NOT EXISTS (SELECT 1 FROM identities WHERE user_id = $1)")
            .bind(current)
            .fetch_one(&mut *tx)
            .await?;
    let existing: Option<Uuid> = sqlx::query_scalar(
        "UPDATE identities SET last_login_at = now()
         WHERE provider = $1 AND subject = $2 RETURNING user_id",
    )
    .bind(provider.as_str())
    .bind(sub)
    .fetch_optional(&mut *tx)
    .await?;
    let target = match existing {
        Some(id) if id == current => return Ok(current),
        Some(id) => id,
        // 처음 보는 로그인 = 회원가입. 익명 사용자가 그대로 계정이 된다 (크레딧·기록 유지).
        None if anonymous => {
            insert_identity(tx, provider, sub, current).await?;
            signup_bonus(tx, provider, sub, current, signup_credits).await?;
            return Ok(current);
        }
        // 이미 다른 계정으로 로그인한 기기가 새 로그인으로 → 새 계정을 만든다 (기존 계정은 그대로).
        None => {
            let id: Uuid = sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
                .fetch_one(&mut *tx)
                .await?;
            insert_identity(tx, provider, sub, id).await?;
            signup_bonus(tx, provider, sub, id, signup_credits).await?;
            id
        }
    };
    sqlx::query("UPDATE devices SET user_id = $1 WHERE token_hash = $2")
        .bind(target)
        .bind(token_hash)
        .execute(&mut *tx)
        .await?;
    if anonymous {
        merge_anonymous(tx, current, target).await?;
    }
    Ok(target)
}

/// 가입 혜택: 이 로그인(회사+번호)이 처음일 때만 크레딧. '한 번만' 키에 로그인 식별값의 sha256 을 쓴다 —
/// 크레딧 원장은 계정을 지워도 남는 기록이라, 지웠다 다시 가입해도 같은 키라서 또 받지 못한다.
/// 이메일 가입은 메일 인증이 없어 여러 개 만들기 쉬우므로 부르는 쪽이 0 을 넘긴다.
async fn signup_bonus(
    tx: &mut PgConnection,
    provider: Provider,
    sub: &str,
    user: Uuid,
    amount: i64,
) -> Result<(), sqlx::Error> {
    if amount <= 0 {
        return Ok(());
    }
    let hash = Sha256::digest(format!("{}\0{sub}", provider.as_str()).as_bytes());
    sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
         VALUES ($1, $2, 'signup_bonus', $3) ON CONFLICT (idem_key) DO NOTHING",
    )
    .bind(user)
    .bind(amount)
    .bind(format!("signup:{}", hex::encode(hash)))
    .execute(&mut *tx)
    .await?;
    Ok(())
}

/// 같은 (회사, 번호)가 동시에 들어오면 기본 키에 걸린다 → `link` 가 한 번 더 해서 있는 계정에 붙는다.
pub(crate) async fn insert_identity(
    tx: &mut PgConnection,
    provider: Provider,
    sub: &str,
    user: Uuid,
) -> Result<(), sqlx::Error> {
    sqlx::query("INSERT INTO identities (provider, subject, user_id) VALUES ($1, $2, $3)")
        .bind(provider.as_str())
        .bind(sub)
        .bind(user)
        .execute(&mut *tx)
        .await?;
    Ok(())
}

/// 익명 사용자가 계정에 붙을 때: 크레딧(원장으로 옮김)·이용 권한·AI 작업과 신고를 넘기고 익명 줄은 지운 표시.
/// 어디로 합쳤는지(`merged_into`)를 남겨, 예전 번호로 늦게 오는 결제·환불 소식도 그 계정에 붙인다.
pub async fn merge_anonymous(
    tx: &mut PgConnection,
    from: Uuid,
    to: Uuid,
) -> Result<(), sqlx::Error> {
    // PRO 기간 크레딧을 먼저 정리한다 (같은 기간 두 번 받기·산 크레딧 거두기 막기, ADR 0030).
    crate::pro_credits::on_merge(tx, from, to).await?;
    let left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta), 0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(from)
    .fetch_one(&mut *tx)
    .await?;
    if left > 0 {
        let key = format!("merge:{from}");
        for (user, delta, idem) in [
            (from, -left, format!("{key}:out")),
            (to, left, format!("{key}:in")),
        ] {
            sqlx::query(
                "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
                 VALUES ($1, $2, 'account_merge', $3) ON CONFLICT (idem_key) DO NOTHING",
            )
            .bind(user)
            .bind(delta)
            .bind(idem)
            .execute(&mut *tx)
            .await?;
        }
    }
    // 같은 상품을 계정이 이미 갖고 있으면 계정 쪽을 둔다. 다만 그쪽은 끝났고 이쪽은 살아 있으면 산 것이 이긴다.
    sqlx::query(
        "DELETE FROM entitlements t USING entitlements e
         WHERE t.user_id = $2 AND e.user_id = $1 AND t.product = e.product
           AND e.status IN ('active', 'grace') AND (e.expires_at IS NULL OR e.expires_at > now())
           AND NOT (t.status IN ('active', 'grace') AND (t.expires_at IS NULL OR t.expires_at > now()))",
    )
    .bind(from)
    .bind(to)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE entitlements e SET user_id = $2
         WHERE e.user_id = $1
           AND NOT EXISTS (SELECT 1 FROM entitlements t WHERE t.user_id = $2 AND t.product = e.product)",
    )
    .bind(from)
    .bind(to)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM entitlements WHERE user_id = $1")
        .bind(from)
        .execute(&mut *tx)
        .await?;
    // 만들던 AI 작업도 따라간다 (안 옮기면 로그인한 뒤 결과를 못 보고, 실패해도 못 돌려받는다).
    // 보낸 표(client_key)가 우연히 겹치면 그 표만 비운다.
    sqlx::query(
        "UPDATE ai_jobs j SET user_id = $2,
                client_key = CASE WHEN EXISTS (SELECT 1 FROM ai_jobs t WHERE t.user_id = $2 AND t.client_key = j.client_key)
                                  THEN NULL ELSE j.client_key END
         WHERE j.user_id = $1",
    )
    .bind(from)
    .bind(to)
    .execute(&mut *tx)
    .await?;
    sqlx::query("UPDATE ai_reports SET user_id = $2 WHERE user_id = $1")
        .bind(from)
        .bind(to)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "UPDATE users SET deleted_at = now(), updated_at = now(), merged_into = $2 WHERE id = $1",
    )
    .bind(from)
    .bind(to)
    .execute(&mut *tx)
    .await?;
    Ok(())
}

// ── HTTP ─────────────────────────────────────────────────────

/// `/v1/me` 와 로그인 응답의 모양.
pub async fn me_json(db: &PgPool, user: Uuid) -> Result<Value, ApiError> {
    // 여러 방법이 붙어 있으면 마지막으로 쓴 것을 보여준다.
    let provider: Option<String> = sqlx::query_scalar(
        "SELECT provider FROM identities WHERE user_id = $1 ORDER BY last_login_at DESC LIMIT 1",
    )
    .bind(user)
    .fetch_optional(db)
    .await?;
    let balance = credits::balance(db, user).await?;
    let detail = crate::pro_credits::detail(db, user).await?;
    let tier = crate::plans::tier(db, user).await?;
    let chat_limit = crate::plans::chat_limit(db, tier).await?;
    let chat_used = crate::plans::chat_used(db, user).await?;
    Ok(json!({
        "user_id": user,
        "credits": balance,
        "credits_detail": detail,
        "plan": tier.name(),
        "chat_today": { "used": chat_used.min(chat_limit), "limit": chat_limit },
        "account": provider.map(|p| json!({ "provider": p })),
    }))
}

pub async fn me(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
) -> Result<impl IntoResponse, ApiError> {
    Ok(Json(me_json(&state.db, user).await?))
}

#[derive(Deserialize)]
pub struct GoogleLogin {
    pub id_token: String,
}

/// 회사 로그인 확인 결과: 그 회사의 사용자 번호와, Apple 이면 연결 끊을 때 쓸 refresh token.
pub(crate) struct Verified {
    pub sub: String,
    pub apple_refresh: Option<String>,
}

/// 회사 로그인 확인 하나로 (로그인·로그인 방법 더하기가 같이 쓴다).
/// [credential]: Google·카카오 = ID 토큰, Apple = 1회용 인가 코드.
pub(crate) async fn verify(
    state: &AppState,
    provider: Provider,
    credential: &str,
) -> Result<Verified, ApiError> {
    let accounts = state.accounts.as_ref().ok_or(ApiError::LoginUnavailable)?;
    let sub = match provider {
        Provider::Google => {
            let g = accounts.google.as_ref().ok_or(ApiError::LoginUnavailable)?;
            verify_id_token(&g.jwks, credential, &GOOGLE_ISSUERS, &g.client_ids).await?
        }
        Provider::Kakao => {
            let k = accounts.kakao.as_ref().ok_or(ApiError::LoginUnavailable)?;
            verify_id_token(&k.jwks, credential, &[KAKAO_ISSUER], &k.app_keys).await?
        }
        Provider::Apple => {
            let a = accounts.apple.as_ref().ok_or(ApiError::LoginUnavailable)?;
            let code = credential.trim();
            if code.is_empty() || code.len() > 1024 {
                return Err(ApiError::BadLogin);
            }
            let (sub, apple_refresh) = a.exchange(code).await?;
            return Ok(Verified { sub, apple_refresh });
        }
        Provider::Password => return Err(ApiError::NotFound),
    };
    Ok(Verified {
        sub,
        apple_refresh: None,
    })
}

/// 새 refresh token 이 왔으면 봉인해 둔다 (계정 삭제·연결 빼기 때 Apple 쪽 연결을 끊으려고).
pub(crate) async fn save_apple_token(
    state: &AppState,
    db: impl sqlx::PgExecutor<'_>,
    user: Uuid,
    refresh: Option<String>,
) -> Result<(), ApiError> {
    let Some(refresh) = refresh else {
        return Ok(());
    };
    let apple = state
        .accounts
        .as_ref()
        .and_then(|a| a.apple.as_ref())
        .ok_or(ApiError::LoginUnavailable)?;
    sqlx::query(
        "INSERT INTO apple_tokens (user_id, sealed) VALUES ($1, $2)
         ON CONFLICT (user_id) DO UPDATE SET sealed = excluded.sealed, updated_at = now()",
    )
    .bind(user)
    .bind(apple.seal(user, &refresh)?)
    .execute(db)
    .await?;
    Ok(())
}

/// Apple 연결 끊기를 보낼 줄에 넣는다 (봉인한 토큰이 있을 때만). 실제로 보내는 건 [work_outbox].
pub(crate) async fn queue_apple_revoke(
    tx: &mut PgConnection,
    user: Uuid,
) -> Result<(), sqlx::Error> {
    let sealed: Option<Vec<u8>> =
        sqlx::query_scalar("DELETE FROM apple_tokens WHERE user_id = $1 RETURNING sealed")
            .bind(user)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some(sealed) = sealed {
        sqlx::query("INSERT INTO outbox (topic, payload) VALUES ($1, $2)")
            .bind(OUTBOX_APPLE_REVOKE)
            .bind(json!({ "user_id": user, "sealed": STANDARD.encode(sealed) }))
            .execute(&mut *tx)
            .await?;
    }
    Ok(())
}

async fn login_with(
    state: &AppState,
    device: AuthDevice,
    provider: Provider,
    credential: &str,
) -> Result<Json<Value>, ApiError> {
    let v = verify(state, provider, credential).await?;
    let user = link(
        &state.db,
        device.user,
        &device.token_hash,
        provider,
        &v.sub,
        state.accounts.as_ref().map_or(0, |a| a.signup_credits),
    )
    .await?;
    save_apple_token(state, &state.db, user, v.apple_refresh).await?;
    tracing::info!(%user, provider = provider.as_str(), "로그인");
    Ok(Json(me_json(&state.db, user).await?))
}

pub async fn login_google(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<GoogleLogin>,
) -> Result<impl IntoResponse, ApiError> {
    login_with(&state, device, Provider::Google, &body.id_token).await
}

pub async fn login_kakao(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<GoogleLogin>,
) -> Result<impl IntoResponse, ApiError> {
    login_with(&state, device, Provider::Kakao, &body.id_token).await
}

#[derive(Deserialize)]
pub struct AppleLogin {
    pub authorization_code: String,
}

pub async fn login_apple(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<AppleLogin>,
) -> Result<impl IntoResponse, ApiError> {
    login_with(&state, device, Provider::Apple, &body.authorization_code).await
}

/// 이 기기만 로그아웃 (기기 토큰을 지운다). 앱은 새 기기로 다시 시작한다.
pub async fn logout(
    State(state): State<AppState>,
    device: AuthDevice,
) -> Result<impl IntoResponse, ApiError> {
    sqlx::query("DELETE FROM devices WHERE token_hash = $1")
        .bind(&device.token_hash)
        .execute(&state.db)
        .await?;
    Ok(StatusCode::NO_CONTENT)
}

/// 계정 삭제 (App Store 5.1.1(v), Google Play 계정 삭제 요건). 모든 기기가 바로 로그아웃된다.
pub async fn delete_me(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
) -> Result<impl IntoResponse, ApiError> {
    let mut tx = state.db.begin().await?;
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    let left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta), 0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .fetch_one(&mut *tx)
    .await?;
    if left > 0 {
        sqlx::query(
            "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
             VALUES ($1, $2, 'account_deleted', $3) ON CONFLICT (idem_key) DO NOTHING",
        )
        .bind(user)
        .bind(-left)
        .bind(format!("delete:{user}"))
        .execute(&mut *tx)
        .await?;
    }
    queue_apple_revoke(&mut tx, user).await?;
    // 이메일 로그인이면 비밀번호·찾기 번호·틀린 기록도 지운다.
    sqlx::query(
        "DELETE FROM password_resets WHERE email IN
           (SELECT subject FROM identities WHERE user_id = $1 AND provider = 'password')",
    )
    .bind(user)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "DELETE FROM login_failures WHERE key IN
           (SELECT 'email:' || subject FROM identities WHERE user_id = $1 AND provider = 'password')",
    )
    .bind(user)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM passwords WHERE user_id = $1")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM identities WHERE user_id = $1")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    sqlx::query(
        "UPDATE users SET birth_year = NULL,
                deleted_at = now(), updated_at = now()
         WHERE id = $1",
    )
    .bind(user)
    .execute(&mut *tx)
    .await?;
    sqlx::query("DELETE FROM devices WHERE user_id = $1")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM entitlements WHERE user_id = $1")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    // 안 끝난 AI 작업은 취소 (크레딧은 위에서 0 으로 맞췄으니 돌려주지 않는다). 만드는 중이던 것도 — 안 그러면
    // 정리가 끝난 뒤 결과가 다시 저장된다. 사진은 다음 정리 때 바로 지우고, 적은 말은 지금 지운다.
    sqlx::query(
        "UPDATE ai_jobs SET status = 'failed', error = 'account_deleted', credits = 0, lease_until = NULL,
                updated_at = now()
         WHERE user_id = $1 AND status IN ('queued', 'running')",
    )
    .bind(user)
    .execute(&mut *tx)
    .await?;
    sqlx::query(
        "UPDATE ai_jobs SET expires_at = LEAST(expires_at, now()), payload = payload - 'prompt', agent = NULL, updated_at = now()
         WHERE user_id = $1",
    )
    .bind(user)
    .execute(&mut *tx)
    .await?;
    tx.commit().await?;
    tracing::info!(%user, "계정 삭제");
    Ok(StatusCode::NO_CONTENT)
}

// ── outbox: Apple 연결 끊기 ─────────────────────────────────

/// 보낼 차례가 된 Apple 연결 끊기를 처리한다. 처리한 수를 돌려준다.
/// 실패하면 지수 간격(최대 하루)으로 다시, [REVOKE_MAX_ATTEMPTS] 번이면 포기하고 기록만 남긴다.
/// 끝난 줄(성공·포기)은 봉인한 토큰을 지운다.
pub async fn work_outbox(db: &PgPool, accounts: Option<&Accounts>) -> anyhow::Result<u64> {
    let mut done = 0;
    for _ in 0..20 {
        let mut tx = db.begin().await?;
        let row: Option<(Uuid, Value, i32)> = sqlx::query_as(
            "SELECT id, payload, attempts FROM outbox
             WHERE topic = $1 AND sent_at IS NULL AND next_at <= now()
             ORDER BY created_at LIMIT 1 FOR UPDATE SKIP LOCKED",
        )
        .bind(OUTBOX_APPLE_REVOKE)
        .fetch_optional(&mut *tx)
        .await?;
        let Some((id, payload, attempts)) = row else {
            break;
        };
        let result = match accounts.and_then(|a| a.apple.as_ref()) {
            None => Err(anyhow::anyhow!("apple_not_configured")),
            Some(apple) => {
                let user = payload["user_id"]
                    .as_str()
                    .and_then(|s| Uuid::parse_str(s).ok());
                let sealed = payload["sealed"]
                    .as_str()
                    .and_then(|s| STANDARD.decode(s).ok());
                match (user, sealed) {
                    (Some(user), Some(sealed)) => match apple.open(user, &sealed) {
                        Ok(token) => apple.revoke(&token).await,
                        Err(e) => Err(e),
                    },
                    _ => Err(anyhow::anyhow!("bad_payload")),
                }
            }
        };
        match result {
            Ok(()) => {
                sqlx::query(
                    "UPDATE outbox SET sent_at = now(), payload = '{}'::jsonb, last_error = NULL,
                            attempts = attempts + 1 WHERE id = $1",
                )
                .bind(id)
                .execute(&mut *tx)
                .await?;
                done += 1;
            }
            Err(e) => {
                let attempts = attempts + 1;
                let msg: String = e.to_string().chars().take(200).collect();
                tracing::warn!(outbox = %id, attempts, error = %msg, "Apple 연결 끊기 실패");
                if attempts >= REVOKE_MAX_ATTEMPTS {
                    sqlx::query(
                        "UPDATE outbox SET sent_at = now(), payload = '{}'::jsonb, attempts = $2,
                                last_error = 'gave_up: ' || $3 WHERE id = $1",
                    )
                    .bind(id)
                    .bind(attempts)
                    .bind(&msg)
                    .execute(&mut *tx)
                    .await?;
                } else {
                    // 1분, 2분, 4분 … 최대 하루.
                    let wait = (60_i64 << attempts.min(11)).min(86_400);
                    sqlx::query(
                        "UPDATE outbox SET attempts = $2, last_error = $3,
                                next_at = now() + make_interval(secs => $4) WHERE id = $1",
                    )
                    .bind(id)
                    .bind(attempts)
                    .bind(&msg)
                    .bind(wait as f64)
                    .execute(&mut *tx)
                    .await?;
                }
            }
        }
        tx.commit().await?;
    }
    Ok(done)
}
