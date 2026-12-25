//! 로그인한 뒤 계정 돌보기 (ADR 0058): 로그인 방법 더하기·빼기, 로그인한 기기 보기·끊기, 비밀번호 바꾸기.
//!
//! - 로그인 방법을 더할 때도 로그인과 똑같이 회사 토큰을 검사한다. 이미 다른 계정에 붙은 로그인은 옮기지 않는다
//!   (`login_taken`) — 두 계정의 크레딧·PRO 를 말없이 합치지 않게.
//! - 마지막 남은 방법은 못 뺀다 (`last_login`) — 계정에 다시 못 들어오게 되니까.
//! - 비밀번호를 바꾸면 이 기기 말고는 모두 로그아웃된다 (비밀번호 찾기와 같은 규칙).

use crate::{
    AppState,
    account::{self, Provider, Verified, insert_identity, is_unique_violation},
    auth::{AuthDevice, AuthUser},
    error::ApiError,
};
use axum::{
    Json,
    extract::{Path, State},
    response::IntoResponse,
};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{Value, json};
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

/// 이메일을 알아볼 만큼만 (`so***@naver.com`). 화면을 남이 봐도 전부는 안 보이게.
pub fn mask_email(email: &str) -> String {
    let Some((local, domain)) = email.split_once('@') else {
        return "***".into();
    };
    let keep = if local.chars().count() > 3 { 2 } else { 1 };
    let head: String = local.chars().take(keep).collect();
    format!("{head}***@{domain}")
}

async fn signed_in(tx: &mut PgConnection, user: Uuid) -> Result<i64, ApiError> {
    // 동시에 두 기기에서 방법을 빼도 하나는 남게 계정 줄을 잠근다.
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM identities WHERE user_id = $1")
        .bind(user)
        .fetch_one(&mut *tx)
        .await?;
    if n == 0 {
        return Err(ApiError::Forbidden("not_signed_in"));
    }
    Ok(n)
}

async fn overview(db: &PgPool, device: &AuthDevice) -> Result<Value, ApiError> {
    let logins: Vec<(String, String, DateTime<Utc>)> = sqlx::query_as(
        "SELECT provider, subject, created_at FROM identities WHERE user_id = $1 ORDER BY created_at, provider",
    )
    .bind(device.user)
    .fetch_all(db)
    .await?;
    if logins.is_empty() {
        return Err(ApiError::Forbidden("not_signed_in"));
    }
    let devices: Vec<(Uuid, Option<String>, DateTime<Utc>, bool)> = sqlx::query_as(
        "SELECT id, platform, last_seen_at, token_hash = $2 FROM devices WHERE user_id = $1
         ORDER BY token_hash = $2 DESC, last_seen_at DESC LIMIT 50",
    )
    .bind(device.user)
    .bind(&device.token_hash)
    .fetch_all(db)
    .await?;
    let logins: Vec<Value> = logins
        .into_iter()
        .map(|(provider, subject, at)| {
            // 회사가 준 번호는 내보낼 이유가 없다. 이메일만 가려서.
            let email = (provider == "password").then(|| mask_email(&subject));
            json!({ "provider": provider, "email": email, "created_at": at })
        })
        .collect();
    let devices: Vec<Value> = devices
        .into_iter()
        .map(|(id, platform, at, current)| {
            json!({ "id": id, "platform": platform, "last_seen_at": at, "current": current })
        })
        .collect();
    Ok(json!({ "logins": logins, "devices": devices }))
}

/// 내 계정의 로그인 방법과 로그인한 기기.
pub async fn get(
    State(state): State<AppState>,
    device: AuthDevice,
) -> Result<impl IntoResponse, ApiError> {
    Ok(Json(overview(&state.db, &device).await?))
}

#[derive(Deserialize)]
pub struct Credential {
    /// Google·카카오 = ID 토큰, Apple = 1회용 인가 코드.
    pub credential: String,
}

fn company(name: &str) -> Result<Provider, ApiError> {
    match name {
        "google" => Ok(Provider::Google),
        "apple" => Ok(Provider::Apple),
        "kakao" => Ok(Provider::Kakao),
        _ => Err(ApiError::NotFound),
    }
}

/// 로그인 방법 하나 더하기. 같은 것을 다시 더하면 그대로 성공.
pub async fn add_login(
    State(state): State<AppState>,
    device: AuthDevice,
    Path(provider): Path<String>,
    Json(body): Json<Credential>,
) -> Result<impl IntoResponse, ApiError> {
    let provider = company(&provider)?;
    let v = account::verify(&state, provider, &body.credential).await?;
    let mut tx = state.db.begin().await?;
    signed_in(&mut tx, device.user).await?;
    let owner: Option<Uuid> =
        sqlx::query_scalar("SELECT user_id FROM identities WHERE provider = $1 AND subject = $2")
            .bind(provider.as_str())
            .bind(&v.sub)
            .fetch_optional(&mut *tx)
            .await?;
    match owner {
        Some(u) if u != device.user => return Err(ApiError::Conflict("login_taken")),
        Some(_) => {}
        None => {
            let has: bool = sqlx::query_scalar(
                "SELECT EXISTS (SELECT 1 FROM identities WHERE user_id = $1 AND provider = $2)",
            )
            .bind(device.user)
            .bind(provider.as_str())
            .fetch_one(&mut *tx)
            .await?;
            if has {
                // 같은 회사의 다른 계정. 먼저 뺀 뒤 더하게 한다 (말없이 바꾸지 않는다).
                return Err(ApiError::Conflict("provider_linked"));
            }
            insert_identity(&mut tx, provider, &v.sub, device.user)
                .await
                .map_err(|e| {
                    // 막 다른 기기가 그 로그인으로 가입했다.
                    if is_unique_violation(&e) {
                        ApiError::Conflict("login_taken")
                    } else {
                        e.into()
                    }
                })?;
            // 더한 것은 '마지막으로 쓴 로그인'이 아니다 (나 탭에 보이는 방식이 바뀌지 않게).
            sqlx::query(
                "UPDATE identities SET last_login_at = 'epoch' WHERE provider = $1 AND subject = $2",
            )
            .bind(provider.as_str())
            .bind(&v.sub)
            .execute(&mut *tx)
            .await?;
        }
    }
    let Verified { apple_refresh, .. } = v;
    account::save_apple_token(&state, &mut *tx, device.user, apple_refresh).await?;
    tx.commit().await?;
    tracing::info!(user = %device.user, provider = provider.as_str(), "로그인 방법 더함");
    Ok(Json(overview(&state.db, &device).await?))
}

/// 로그인 방법 빼기. 이미 없으면 그대로 성공.
pub async fn remove_login(
    State(state): State<AppState>,
    device: AuthDevice,
    Path(name): Path<String>,
) -> Result<impl IntoResponse, ApiError> {
    if name != "password" {
        company(&name)?;
    }
    let mut tx = state.db.begin().await?;
    let count = signed_in(&mut tx, device.user).await?;
    let subject: Option<String> =
        sqlx::query_scalar("SELECT subject FROM identities WHERE user_id = $1 AND provider = $2")
            .bind(device.user)
            .bind(&name)
            .fetch_optional(&mut *tx)
            .await?;
    if let Some(subject) = subject {
        if count < 2 {
            return Err(ApiError::Conflict("last_login"));
        }
        sqlx::query("DELETE FROM identities WHERE user_id = $1 AND provider = $2")
            .bind(device.user)
            .bind(&name)
            .execute(&mut *tx)
            .await?;
        match name.as_str() {
            "apple" => account::queue_apple_revoke(&mut tx, device.user).await?,
            "password" => {
                sqlx::query("DELETE FROM passwords WHERE user_id = $1")
                    .bind(device.user)
                    .execute(&mut *tx)
                    .await?;
                sqlx::query("DELETE FROM password_resets WHERE email = $1")
                    .bind(&subject)
                    .execute(&mut *tx)
                    .await?;
            }
            _ => {}
        }
        tracing::info!(user = %device.user, provider = name, "로그인 방법 뺌");
    }
    tx.commit().await?;
    Ok(Json(overview(&state.db, &device).await?))
}

/// 다른 기기 하나 로그아웃. 내 계정의 기기가 아니면 404, 지금 기기는 /auth/logout 으로.
pub async fn remove_device(
    State(state): State<AppState>,
    device: AuthDevice,
    Path(id): Path<Uuid>,
) -> Result<impl IntoResponse, ApiError> {
    let n = sqlx::query("DELETE FROM devices WHERE id = $1 AND user_id = $2 AND token_hash <> $3")
        .bind(id)
        .bind(device.user)
        .bind(&device.token_hash)
        .execute(&state.db)
        .await?
        .rows_affected();
    if n == 0 {
        return Err(ApiError::NotFound);
    }
    Ok(Json(overview(&state.db, &device).await?))
}

/// 이 기기 말고 모두 로그아웃.
pub async fn remove_other_devices(
    State(state): State<AppState>,
    device: AuthDevice,
) -> Result<impl IntoResponse, ApiError> {
    sign_out_others(&state.db, &device).await?;
    Ok(Json(overview(&state.db, &device).await?))
}

pub(crate) async fn sign_out_others(
    db: impl sqlx::PgExecutor<'_>,
    device: &AuthDevice,
) -> Result<(), sqlx::Error> {
    sqlx::query("DELETE FROM devices WHERE user_id = $1 AND token_hash <> $2")
        .bind(device.user)
        .bind(&device.token_hash)
        .execute(db)
        .await?;
    Ok(())
}

/// 이 사용자의 이메일 로그인 이름 (없으면 회사 로그인만 쓰는 계정).
pub(crate) async fn email_of(db: &PgPool, user: AuthUser) -> Result<Option<String>, sqlx::Error> {
    sqlx::query_scalar(
        "SELECT subject FROM identities WHERE user_id = $1 AND provider = 'password'",
    )
    .bind(user.0)
    .fetch_optional(db)
    .await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn 이메일은_앞_두_글자만_보인다() {
        assert_eq!(mask_email("sodam@naver.com"), "so***@naver.com");
        assert_eq!(mask_email("abc@naver.com"), "a***@naver.com");
        assert_eq!(mask_email("a@naver.com"), "a***@naver.com");
        assert_eq!(mask_email("이상한값"), "***");
    }
}
