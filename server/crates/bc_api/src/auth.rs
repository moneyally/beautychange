//! 기기 토큰. 계정(Apple·Google 로그인)은 S6 — 그 전까지는 앱 설치 하나가 익명 사용자 하나다.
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

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, ApiError> {
        let token = parts
            .headers
            .get(axum::http::header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.strip_prefix("Bearer "))
            .map(str::trim)
            .filter(|t| !t.is_empty() && t.len() <= 128)
            .ok_or(ApiError::Unauthorized)?;
        let user: Option<Uuid> = sqlx::query_scalar(
            "UPDATE devices SET last_seen_at = now() WHERE token_hash = $1
             RETURNING user_id",
        )
        .bind(hash(token))
        .fetch_optional(&state.db)
        .await?;
        user.map(AuthUser).ok_or(ApiError::Unauthorized)
    }
}
