//! 이메일+비밀번호 가입·로그인·비밀번호 찾기 (ADR 0027).
//!
//! - 비밀번호는 Argon2id(OWASP 권장 m=19 MiB, t=2, p=1)로만 저장한다. 원래 비밀번호·되돌릴 수 있는 값은 남기지 않는다.
//! - 로그인 이름 = 이메일 (소문자·앞뒤 공백 정리). `identities(provider='password', subject=이메일)`.
//! - 틀린 시도는 이메일·기기마다 세어 잠깐 잠근다 (무작정 대입 막기). 없는 이메일도 같은 오류·비슷한 시간.
//! - 비밀번호 찾기: 6자리 번호를 메일로 (10분·한 번·5번 틀리면 폐기, DB 엔 HMAC 만).
//!   바꾸면 그 계정의 다른 기기는 모두 로그아웃된다. 메일 설정이 없는 서버는 찾기를 끈다(`/v1/auth/options`).

use crate::{
    AppState,
    account::{Provider, insert_identity, is_unique_violation, link, me_json, merge_anonymous},
    ai::too_young,
    auth::{AuthDevice, AuthUser},
    error::ApiError,
    manage,
};
use argon2::{
    Algorithm, Argon2, Params, PasswordHash, PasswordHasher, PasswordVerifier, Version,
    password_hash::{SaltString, rand_core::OsRng},
};
use axum::{Json, extract::State, http::StatusCode, response::IntoResponse};
use chrono::Datelike;
use hmac::{Hmac, Mac};
use serde::Deserialize;
use serde_json::json;
use sha2::Sha256;
use sqlx::{PgConnection, PgPool};
use std::sync::LazyLock;
use std::time::Duration;
use uuid::Uuid;

pub const MIN_LEN: usize = 8;
pub const MAX_LEN: usize = 128;
/// 이 시간 안에 이만큼 틀리면 잠근다.
pub const LOCK_WINDOW: Duration = Duration::from_secs(15 * 60);
pub const MAX_FAILS_PER_EMAIL: i64 = 5;
pub const MAX_FAILS_PER_DEVICE: i64 = 20;
pub const RESET_TTL: Duration = Duration::from_secs(10 * 60);
pub const RESET_MAX_TRIES: i32 = 5;
/// 같은 이메일로 번호를 다시 받으려면 기다리는 시간.
pub const RESET_RESEND: Duration = Duration::from_secs(60);

/// 흔히 털린 비밀번호 (앞부분). 길이 8자 이상인 것만 — 짧은 건 길이 검사가 막는다.
const COMMON: &[&str] = &[
    "12345678",
    "123456789",
    "1234567890",
    "password",
    "password1",
    "qwerty123",
    "qwertyuiop",
    "11111111",
    "00000000",
    "88888888",
    "87654321",
    "iloveyou",
    "1q2w3e4r",
    "1q2w3e4r5t",
    "qwer1234",
    "asdf1234",
    "zxcv1234",
    "abcd1234",
    "a1234567",
    "aa123456",
    "abc12345",
    "sunshine",
    "princess",
    "baseball",
    "football",
    "superman",
    "whatever",
    "trustno1",
    "q1w2e3r4",
    "1qaz2wsx",
    "passw0rd",
    "welcome1",
    "letmein1",
    "admin123",
    "12341234",
    "11223344",
    "asdfasdf",
    "qwerasdf",
    "loveyou1",
    "dragon12",
];

static ARGON: LazyLock<Argon2<'static>> = LazyLock::new(|| {
    let params = Params::new(19 * 1024, 2, 1, None).expect("argon2 값");
    Argon2::new(Algorithm::Argon2id, Version::V0x13, params)
});

/// 없는 이메일로 로그인할 때도 같은 시간이 걸리게 비교할 가짜 해시.
static DUMMY_HASH: LazyLock<String> = LazyLock::new(|| hash_blocking("not-a-real-password-0"));

fn hash_blocking(password: &str) -> String {
    let salt = SaltString::generate(&mut OsRng);
    ARGON
        .hash_password(password.as_bytes(), &salt)
        .expect("argon2 해시")
        .to_string()
}

fn verify_blocking(password: &str, phc: &str) -> bool {
    PasswordHash::new(phc).is_ok_and(|h| ARGON.verify_password(password.as_bytes(), &h).is_ok())
}

/// 비밀번호 해시는 일부러 느리다(수십 ms) → 요청 스레드를 막지 않게 따로 돌린다.
async fn hash(password: String) -> Result<String, ApiError> {
    tokio::task::spawn_blocking(move || hash_blocking(&password))
        .await
        .map_err(|e| ApiError::Internal(e.into()))
}

async fn verify(password: String, phc: Option<String>) -> Result<bool, ApiError> {
    tokio::task::spawn_blocking(move || {
        let ok = verify_blocking(&password, phc.as_deref().unwrap_or(&DUMMY_HASH));
        ok && phc.is_some()
    })
    .await
    .map_err(|e| ApiError::Internal(e.into()))
}

/// 이메일 정리: 앞뒤 공백 빼고 소문자. 모양이 이상하면 None.
pub fn normalize_email(raw: &str) -> Option<String> {
    let e = raw.trim().to_lowercase();
    if e.len() > 254 || e.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }
    let (local, domain) = e.split_once('@')?;
    let ok = !local.is_empty()
        && local.len() <= 64
        && !domain.contains('@')
        && domain.contains('.')
        && !domain.starts_with('.')
        && !domain.ends_with('.')
        && !domain.contains("..");
    ok.then_some(e)
}

/// 비밀번호 규칙 (NIST 800-63B: 길이 + 털린 목록. 섞어 쓰기 강요는 안 함).
pub fn check_password(password: &str, email: &str) -> Result<(), ApiError> {
    let n = password.chars().count();
    if n < MIN_LEN {
        return Err(ApiError::BadRequest("password_too_short"));
    }
    if n > MAX_LEN {
        return Err(ApiError::BadRequest("password_too_long"));
    }
    let lower = password.to_lowercase();
    let local = email.split('@').next().unwrap_or_default();
    let same_char = password
        .chars()
        .next()
        .is_some_and(|first| password.chars().all(|c| c == first));
    if COMMON.contains(&lower.as_str()) || same_char || (local.len() >= 4 && lower == local) {
        return Err(ApiError::BadRequest("password_too_common"));
    }
    Ok(())
}

// ── 잠금 ─────────────────────────────────────────────────────

fn device_key(token_hash: &[u8]) -> String {
    format!("device:{}", hex::encode(token_hash))
}

async fn locked(db: &PgPool, email: &str, token_hash: &[u8]) -> Result<bool, ApiError> {
    let (by_email, by_device): (i64, i64) = sqlx::query_as(
        "SELECT count(*) FILTER (WHERE key = $1), count(*) FILTER (WHERE key = $2)
         FROM login_failures WHERE at > now() - make_interval(secs => $3)",
    )
    .bind(format!("email:{email}"))
    .bind(device_key(token_hash))
    .bind(LOCK_WINDOW.as_secs_f64())
    .fetch_one(db)
    .await?;
    Ok(by_email >= MAX_FAILS_PER_EMAIL || by_device >= MAX_FAILS_PER_DEVICE)
}

async fn record_failure(db: &PgPool, email: &str, token_hash: &[u8]) -> Result<(), ApiError> {
    sqlx::query("INSERT INTO login_failures (key) VALUES ($1), ($2)")
        .bind(format!("email:{email}"))
        .bind(device_key(token_hash))
        .execute(db)
        .await?;
    // 오래된 줄은 그때그때 정리한다 (작은 표).
    sqlx::query("DELETE FROM login_failures WHERE at < now() - interval '1 day'")
        .execute(db)
        .await?;
    Ok(())
}

// ── 가입·로그인 ──────────────────────────────────────────────

#[derive(Deserialize)]
pub struct SignupBody {
    pub email: String,
    pub password: String,
    /// 기기를 만들 때 출생연도를 안 보냈으면 여기서.
    pub birth_year: Option<i32>,
}

/// 가입: 이메일이 이미 있으면 `email_taken` (남의 계정에 붙지 않게 — 로그인은 따로).
/// 익명 기기면 그 사용자가 계정이 되고(크레딧 유지), 이미 다른 계정으로 로그인한 기기면 새 계정.
pub async fn signup(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<SignupBody>,
) -> Result<impl IntoResponse, ApiError> {
    let email = normalize_email(&body.email).ok_or(ApiError::BadRequest("bad_email"))?;
    check_password(&body.password, &email)?;
    let phc = hash(body.password).await?;
    let mut tx = state.db.begin().await?;
    let birth: Option<i32> =
        sqlx::query_scalar("SELECT birth_year FROM users WHERE id = $1 FOR UPDATE")
            .bind(device.user)
            .fetch_one(&mut *tx)
            .await?;
    let birth = birth.or(body.birth_year);
    // 올해 15살이 안 되면 가입을 받지 않는다 (ADR 0044). 출생연도를 모르면 받지 않는다.
    if birth.is_none() || too_young(birth, chrono::Utc::now().year()) {
        return Err(ApiError::Forbidden("minor_restricted"));
    }
    let user = match signup_tx(
        &mut tx,
        device.user,
        &device.token_hash,
        &email,
        &phc,
        birth,
    )
    .await
    {
        Ok(u) => u,
        Err(e) if is_unique_violation(&e) => return Err(ApiError::Conflict("email_taken")),
        Err(e) => return Err(e.into()),
    };
    tx.commit().await?;
    tracing::info!(%user, "이메일 가입");
    Ok(Json(me_json(&state.db, user).await?))
}

async fn signup_tx(
    tx: &mut PgConnection,
    current: Uuid,
    token_hash: &[u8],
    email: &str,
    phc: &str,
    birth: Option<i32>,
) -> Result<Uuid, sqlx::Error> {
    let anonymous: bool =
        sqlx::query_scalar("SELECT NOT EXISTS (SELECT 1 FROM identities WHERE user_id = $1)")
            .bind(current)
            .fetch_one(&mut *tx)
            .await?;
    let user = if anonymous {
        sqlx::query("UPDATE users SET birth_year = $2, updated_at = now() WHERE id = $1")
            .bind(current)
            .bind(birth)
            .execute(&mut *tx)
            .await?;
        current
    } else {
        sqlx::query_scalar("INSERT INTO users (birth_year) VALUES ($1) RETURNING id")
            .bind(birth)
            .fetch_one(&mut *tx)
            .await?
    };
    // 이미 있는 이메일이면 여기서 기본 키에 걸린다 → email_taken.
    insert_identity(tx, Provider::Password, email, user).await?;
    sqlx::query("INSERT INTO passwords (user_id, hash) VALUES ($1, $2)")
        .bind(user)
        .bind(phc)
        .execute(&mut *tx)
        .await?;
    if user != current {
        sqlx::query("UPDATE devices SET user_id = $1 WHERE token_hash = $2")
            .bind(user)
            .bind(token_hash)
            .execute(&mut *tx)
            .await?;
    }
    Ok(user)
}

#[derive(Deserialize)]
pub struct LoginBody {
    pub email: String,
    pub password: String,
}

pub async fn login(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<LoginBody>,
) -> Result<impl IntoResponse, ApiError> {
    // 모양이 이상한 이메일도 '틀림'으로 (있는지 없는지 알리지 않는다).
    let email = normalize_email(&body.email).unwrap_or_default();
    if body.password.chars().count() > MAX_LEN {
        return Err(ApiError::BadLogin);
    }
    if locked(&state.db, &email, &device.token_hash).await? {
        return Err(ApiError::TooManyAttempts);
    }
    let found: Option<(Uuid, String)> = sqlx::query_as(
        "SELECT p.user_id, p.hash FROM identities i JOIN passwords p ON p.user_id = i.user_id
         WHERE i.provider = 'password' AND i.subject = $1",
    )
    .bind(&email)
    .fetch_optional(&state.db)
    .await?;
    let ok = verify(body.password, found.as_ref().map(|f| f.1.clone())).await?;
    if !ok {
        record_failure(&state.db, &email, &device.token_hash).await?;
        return Err(ApiError::BadLogin);
    }
    sqlx::query("DELETE FROM login_failures WHERE key = $1")
        .bind(format!("email:{email}"))
        .execute(&state.db)
        .await?;
    let user = link(
        &state.db,
        device.user,
        &device.token_hash,
        Provider::Password,
        &email,
        0,
    )
    .await?;
    tracing::info!(%user, "이메일 로그인");
    Ok(Json(me_json(&state.db, user).await?))
}

// ── 비밀번호 찾기 ─────────────────────────────────────────────

/// 메일 보내기 (Resend HTTP API). 키·보내는 주소가 없으면 None → 비밀번호 찾기를 끈다.
pub struct Mailer {
    pub api_key: String,
    pub from: String,
    /// 시험에서만 바꾼다. 기본 https://api.resend.com
    pub base: String,
    pub http: reqwest::Client,
    /// 번호 HMAC 키 (서버 비밀, BC_STORAGE_KEY).
    pub code_key: Vec<u8>,
}

pub const RESEND_BASE: &str = "https://api.resend.com";

impl Mailer {
    fn code_mac(&self, email: &str, code: &str) -> Vec<u8> {
        let mut m = Hmac::<Sha256>::new_from_slice(&self.code_key).expect("HMAC 키");
        m.update(email.as_bytes());
        m.update(b"\0");
        m.update(code.as_bytes());
        m.finalize().into_bytes().to_vec()
    }

    async fn send_code(&self, to: &str, code: &str) -> Result<(), ApiError> {
        let text = format!(
            "뷰티체인지 비밀번호를 바꾸는 번호예요: {code}\n\n10분 안에 앱에 넣어 주세요.\n\
             직접 요청하지 않았다면 이 메일은 지워도 돼요. 비밀번호는 바뀌지 않아요."
        );
        let res = self
            .http
            .post(format!("{}/emails", self.base.trim_end_matches('/')))
            .bearer_auth(&self.api_key)
            .json(&json!({
                "from": self.from,
                "to": [to],
                "subject": format!("[뷰티체인지] 비밀번호 바꾸기 번호 {code}"),
                "text": text,
            }))
            .send()
            .await
            .map_err(|e| {
                tracing::warn!(error = %e, "메일 서버에 닿지 못함");
                ApiError::LoginUnavailable
            })?;
        if !res.status().is_success() {
            tracing::warn!(status = %res.status(), "메일 보내기 실패");
            return Err(ApiError::LoginUnavailable);
        }
        Ok(())
    }
}

/// 6자리 번호 (안전한 난수, 0 으로 시작해도 6자리).
fn new_code() -> Result<String, ApiError> {
    let mut b = [0u8; 4];
    getrandom::fill(&mut b).map_err(|e| ApiError::Internal(anyhow::anyhow!("난수: {e}")))?;
    Ok(format!("{:06}", u32::from_le_bytes(b) % 1_000_000))
}

/// 앱이 무엇을 보여 줄지 (메일 설정이 없으면 '비밀번호 찾기'를 숨긴다).
pub async fn options(State(state): State<AppState>) -> impl IntoResponse {
    Json(json!({ "password_reset": state.mailer.is_some() }))
}

#[derive(Deserialize)]
pub struct ResetStartBody {
    pub email: String,
}

/// 번호 보내기. 가입한 이메일이든 아니든 같은 답(204) — 누가 가입했는지 알 수 없게.
pub async fn reset_start(
    State(state): State<AppState>,
    _device: AuthDevice,
    Json(body): Json<ResetStartBody>,
) -> Result<impl IntoResponse, ApiError> {
    let mailer = state.mailer.as_ref().ok_or(ApiError::LoginUnavailable)?;
    let Some(email) = normalize_email(&body.email) else {
        return Ok(StatusCode::NO_CONTENT);
    };
    let known: bool = sqlx::query_scalar(
        "SELECT EXISTS (SELECT 1 FROM identities WHERE provider = 'password' AND subject = $1)",
    )
    .bind(&email)
    .fetch_one(&state.db)
    .await?;
    if !known {
        return Ok(StatusCode::NO_CONTENT);
    }
    let code = new_code()?;
    // 1분 안에 또 보내지 않는다. 새 번호를 보내면 예전 번호는 못 쓴다 (한 줄 덮어쓰기).
    let stored = sqlx::query(
        "INSERT INTO password_resets (email, code_mac, expires_at)
         VALUES ($1, $2, now() + make_interval(secs => $3))
         ON CONFLICT (email) DO UPDATE
           SET code_mac = excluded.code_mac, expires_at = excluded.expires_at, tries = 0,
               sent_at = now()
           WHERE password_resets.sent_at < now() - make_interval(secs => $4)",
    )
    .bind(&email)
    .bind(mailer.code_mac(&email, &code))
    .bind(RESET_TTL.as_secs_f64())
    .bind(RESET_RESEND.as_secs_f64())
    .execute(&state.db)
    .await?;
    if stored.rows_affected() == 1 {
        mailer.send_code(&email, &code).await?;
    }
    Ok(StatusCode::NO_CONTENT)
}

#[derive(Deserialize)]
pub struct ResetFinishBody {
    pub email: String,
    pub code: String,
    pub new_password: String,
}

/// 번호가 맞으면 비밀번호를 바꾸고, 그 계정의 다른 기기는 모두 로그아웃 → 이 기기만 로그인.
pub async fn reset_finish(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<ResetFinishBody>,
) -> Result<impl IntoResponse, ApiError> {
    let mailer = state.mailer.as_ref().ok_or(ApiError::LoginUnavailable)?;
    let email = normalize_email(&body.email).ok_or(ApiError::BadRequest("bad_code"))?;
    check_password(&body.new_password, &email)?;
    let code = body.code.trim();
    if code.len() != 6 || !code.chars().all(|c| c.is_ascii_digit()) {
        return Err(ApiError::BadRequest("bad_code"));
    }
    // 번호 맞히기도 로그인처럼 이메일·기기마다 세어 막는다 (새 번호를 계속 받아 대입하지 못하게).
    if locked(&state.db, &email, &device.token_hash).await? {
        return Err(ApiError::TooManyAttempts);
    }
    let phc = hash(body.new_password).await?;
    let mut tx = state.db.begin().await?;
    let row: Option<(Vec<u8>, i32, bool)> = sqlx::query_as(
        "SELECT code_mac, tries, expires_at > now() FROM password_resets WHERE email = $1 FOR UPDATE",
    )
    .bind(&email)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((mac, tries, alive)) = row else {
        return Err(ApiError::BadRequest("bad_code"));
    };
    if !alive || tries >= RESET_MAX_TRIES {
        sqlx::query("DELETE FROM password_resets WHERE email = $1")
            .bind(&email)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        return Err(ApiError::BadRequest("code_expired"));
    }
    let given = mailer.code_mac(&email, code);
    if !constant_eq(&given, &mac) {
        sqlx::query("UPDATE password_resets SET tries = tries + 1 WHERE email = $1")
            .bind(&email)
            .execute(&mut *tx)
            .await?;
        tx.commit().await?;
        record_failure(&state.db, &email, &device.token_hash).await?;
        return Err(ApiError::BadRequest("bad_code"));
    }
    sqlx::query("DELETE FROM password_resets WHERE email = $1")
        .bind(&email)
        .execute(&mut *tx)
        .await?;
    let user: Uuid = sqlx::query_scalar(
        "SELECT user_id FROM identities WHERE provider = 'password' AND subject = $1",
    )
    .bind(&email)
    .fetch_one(&mut *tx)
    .await?;
    sqlx::query("UPDATE passwords SET hash = $2, updated_at = now() WHERE user_id = $1")
        .bind(user)
        .bind(&phc)
        .execute(&mut *tx)
        .await?;
    // 다른 기기 로그인은 모두 끊는다 (비밀번호가 새어 바꾸는 경우).
    sqlx::query("DELETE FROM devices WHERE user_id = $1 AND token_hash <> $2")
        .bind(user)
        .bind(&device.token_hash)
        .execute(&mut *tx)
        .await?;
    let anonymous: bool =
        sqlx::query_scalar("SELECT NOT EXISTS (SELECT 1 FROM identities WHERE user_id = $1)")
            .bind(device.user)
            .fetch_one(&mut *tx)
            .await?;
    if device.user != user {
        sqlx::query("UPDATE devices SET user_id = $1 WHERE token_hash = $2")
            .bind(user)
            .bind(&device.token_hash)
            .execute(&mut *tx)
            .await?;
        if anonymous {
            merge_anonymous(&mut tx, device.user, user).await?;
        }
    }
    sqlx::query("DELETE FROM login_failures WHERE key = $1")
        .bind(format!("email:{email}"))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    tracing::info!(%user, "비밀번호 바꿈");
    Ok(Json(me_json(&state.db, user).await?))
}

#[derive(Deserialize)]
pub struct ChangeBody {
    pub current_password: String,
    pub new_password: String,
}

/// 로그인한 채로 비밀번호 바꾸기 (ADR 0058). 지금 비밀번호를 다시 묻는다 — 잠깐 빌려준 폰에서 못 바꾸게.
/// 바꾸면 다른 기기는 모두 로그아웃된다. 틀린 횟수는 로그인과 같이 센다.
pub async fn change(
    State(state): State<AppState>,
    device: AuthDevice,
    Json(body): Json<ChangeBody>,
) -> Result<impl IntoResponse, ApiError> {
    let email = manage::email_of(&state.db, AuthUser(device.user))
        .await?
        .ok_or(ApiError::Conflict("no_password"))?;
    if body.current_password.chars().count() > MAX_LEN {
        return Err(ApiError::BadLogin);
    }
    if locked(&state.db, &email, &device.token_hash).await? {
        return Err(ApiError::TooManyAttempts);
    }
    let old: Option<String> = sqlx::query_scalar("SELECT hash FROM passwords WHERE user_id = $1")
        .bind(device.user)
        .fetch_optional(&state.db)
        .await?;
    if !verify(body.current_password.clone(), old.clone()).await? {
        record_failure(&state.db, &email, &device.token_hash).await?;
        return Err(ApiError::BadLogin);
    }
    check_password(&body.new_password, &email)?;
    if body.new_password == body.current_password {
        return Err(ApiError::BadRequest("password_same"));
    }
    let phc = hash(body.new_password).await?;
    let mut tx = state.db.begin().await?;
    // 확인한 뒤 다른 기기가 먼저 바꿨으면(예: 비밀번호 찾기) 덮지 않는다.
    let n = sqlx::query(
        "UPDATE passwords SET hash = $2, updated_at = now() WHERE user_id = $1 AND hash = $3",
    )
    .bind(device.user)
    .bind(phc)
    .bind(old)
    .execute(&mut *tx)
    .await?
    .rows_affected();
    if n == 0 {
        return Err(ApiError::BadLogin);
    }
    manage::sign_out_others(&mut *tx, &device).await?;
    sqlx::query("DELETE FROM password_resets WHERE email = $1")
        .bind(&email)
        .execute(&mut *tx)
        .await?;
    sqlx::query("DELETE FROM login_failures WHERE key = $1")
        .bind(format!("email:{email}"))
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    tracing::info!(user = %device.user, "비밀번호 바꿈 (로그인한 채로)");
    Ok(StatusCode::NO_CONTENT)
}

fn constant_eq(a: &[u8], b: &[u8]) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn 이메일은_소문자로_정리하고_모양이_이상하면_거절한다() {
        assert_eq!(
            normalize_email("  Ab.C@Naver.COM "),
            Some("ab.c@naver.com".into())
        );
        for bad in [
            "",
            "a",
            "a@b",
            "@b.com",
            "a@@b.com",
            "a b@c.com",
            "a@.com",
            "a@b..com",
            "a@b.com.",
        ] {
            assert_eq!(normalize_email(bad), None, "{bad}");
        }
    }

    #[test]
    fn 비밀번호는_8자_이상이고_흔한_것과_이메일과_같은_것은_거절한다() {
        assert!(
            check_password("벚꽃엔딩좋아요", "a@b.com").is_err(),
            "한글 7자"
        );
        assert!(check_password("short7!", "a@b.com").is_err());
        assert!(check_password("Password1", "a@b.com").is_err());
        assert!(check_password("aaaaaaaaaa", "a@b.com").is_err());
        assert!(check_password("yunajin", "yunajin@b.com").is_err());
        assert!(check_password("yunajin98", "yunajin98@b.com").is_err());
        assert!(
            check_password("벚꽃엔딩너무좋아", "a@b.com").is_ok(),
            "한글 8자"
        );
        assert!(check_password("blue-sky-2026", "a@b.com").is_ok());
        assert!(
            check_password(&"x1".repeat(65), "a@b.com").is_err(),
            "129자"
        );
    }

    #[test]
    fn 해시는_매번_다르고_원래_비밀번호로만_맞는다() {
        let a = hash_blocking("blue-sky-2026");
        let b = hash_blocking("blue-sky-2026");
        assert_ne!(a, b, "소금이 달라야 한다");
        assert!(a.starts_with("$argon2id$v=19$m=19456,t=2,p=1$"), "{a}");
        assert!(!a.contains("blue-sky"));
        assert!(verify_blocking("blue-sky-2026", &a));
        assert!(!verify_blocking("blue-sky-2027", &a));
    }

    #[test]
    fn 번호는_늘_6자리_숫자다() {
        for _ in 0..200 {
            let c = new_code().unwrap();
            assert_eq!(c.len(), 6);
            assert!(c.chars().all(|x| x.is_ascii_digit()));
        }
    }
}
