//! 밖으로 나가는 오류 모양 하나: `{"error": {"code": "...", "message": "..."}}`.
//! 내부 오류 내용(SQL·경로)은 응답에 넣지 않고 로그로만.

use axum::{
    Json,
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde_json::json;

#[derive(Debug, thiserror::Error)]
pub enum ApiError {
    #[error("db unavailable")]
    DbUnavailable(#[source] sqlx::Error),
    #[error("internal")]
    Internal(#[from] anyhow::Error),
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let (status, code) = match &self {
            ApiError::DbUnavailable(_) => (StatusCode::SERVICE_UNAVAILABLE, "db_unavailable"),
            ApiError::Internal(_) => (StatusCode::INTERNAL_SERVER_ERROR, "internal"),
        };
        tracing::error!(error = ?self, code, "request failed");
        (
            status,
            Json(json!({ "error": { "code": code, "message": code } })),
        )
            .into_response()
    }
}
