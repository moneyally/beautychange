//! `GET /v1/health` — 서버와 DB 가 살아 있는지. 배포·감시가 이걸 본다.

use crate::{AppState, error::ApiError};
use axum::{Json, extract::State};
use serde::Serialize;

#[derive(Serialize, Debug, PartialEq)]
pub struct Health {
    pub status: &'static str,
    pub version: &'static str,
    /// 적용된 마지막 마이그레이션 번호 (없으면 0)
    pub schema: i64,
}

pub async fn health(State(st): State<AppState>) -> Result<Json<Health>, ApiError> {
    let schema: Option<i64> =
        sqlx::query_scalar("SELECT max(version) FROM _sqlx_migrations WHERE success")
            .fetch_one(&st.db)
            .await
            .map_err(ApiError::DbUnavailable)?;
    Ok(Json(Health {
        status: "ok",
        version: st.version,
        schema: schema.unwrap_or(0),
    }))
}
