//! 기기 토큰. 앱 설치 하나 = 기기 하나. 로그인 전에는 기기마다 익명 사용자, 로그인하면 기기가 그 계정을 가리킨다
//! (`account.rs`, ADR 0026). 로그아웃은 기기 줄을 지우고, 앱은 새 기기로 다시 시작한다.
//!
//! - 토큰 원문은 만들 때 한 번만 돌려주고, DB 에는 sha256 만 둔다 (DB 가 새도 토큰을 못 쓰게).
//! - 토큰만으로는 크레딧을 못 만든다. 새 기기는 `BC_FREE_CREDITS`(기본 0) 만큼만 받는다.

use crate::{AppState, error::ApiError};
use axum::{extract::FromRequestParts, http::request::Parts};
use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use sha2::{Digest, Sha256};
use uuid::Uuid;

/// 요청한 사용자.
#[derive(Debug, Clone, Copy)]
pub struct AuthUser(pub Uuid);

pub fn hash(token: &str) -> Vec<u8> {
    Sha256::digest(token.as_bytes()).to_vec()
}

/// 256비트 난수 토큰.
pub fn new_token() -> anyhow::Result<String> {
    let mut b = [0u8; 32];
    getrandom::fill(&mut b).map_err(|e| anyhow::anyhow!("난수: {e}"))?;
    Ok(URL_SAFE_NO_PAD.encode(b))
}

/// 요청한 기기 (토큰 해시)와 그 기기가 가리키는 사용자. 로그인·로그아웃처럼 기기 자체를 바꾸는 경로가 쓴다.
#[derive(Debug, Clone)]
pub struct AuthDevice {
    pub user: Uuid,
    pub token_hash: Vec<u8>,
}

async fn resolve(parts: &Parts, state: &AppState) -> Result<AuthDevice, ApiError> {
    let token = parts
        .headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.strip_prefix("Bearer "))
        .map(str::trim)
        .filter(|t| !t.is_empty() && t.len() <= 128)
        .ok_or(ApiError::Unauthorized)?;
    let token_hash = hash(token);
    let user: Option<Uuid> = sqlx::query_scalar(
        "UPDATE devices SET last_seen_at = now() WHERE token_hash = $1
         RETURNING user_id",
    )
    .bind(&token_hash)
    .fetch_optional(&state.db)
    .await?;
    let user = user.ok_or(ApiError::Unauthorized)?;
    Ok(AuthDevice { user, token_hash })
}

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, ApiError> {
        Ok(AuthUser(resolve(parts, state).await?.user))
    }
}

impl FromRequestParts<AppState> for AuthDevice {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, ApiError> {
        resolve(parts, state).await
    }
}
