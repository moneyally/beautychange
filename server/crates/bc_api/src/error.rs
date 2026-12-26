//! 밖으로 나가는 오류 모양 하나: `{"error": {"code": "...", "message": "..."}}`.
//! 내부 오류 내용(SQL·경로)은 응답에 넣지 않고 로그로만. 코드 이름은 앱이 문구를 고르는 열쇠다.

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
    /// 토큰이 없거나 틀림.
    #[error("unauthorized")]
    Unauthorized,
    /// 없거나 남의 것 (남의 것도 '없음'으로 — 있는지조차 알리지 않는다).
    #[error("not found")]
    NotFound,
    /// 요청이 잘못됨. 코드: bad_template, bad_variants, prompt_too_long, prompt_not_allowed,
    /// missing_image, too_many_images, consent_required, prompt_required, mask_required, mask_not_allowed,
    /// bad_mask, bad_request, bad_reason, note_too_long, bad_status
    #[error("bad request: {0}")]
    BadRequest(&'static str),
    /// 사진 형식이 png·jpeg·webp 가 아님.
    #[error("unsupported media")]
    UnsupportedMedia,
    #[error("too large")]
    TooLarge,
    #[error("insufficient credits")]
    InsufficientCredits,
    /// 코드: minor_restricted, not_signed_in
    #[error("forbidden: {0}")]
    Forbidden(&'static str),
    /// 결과 사진이 24시간이 지나 지워짐.
    #[error("gone")]
    Gone,
    /// AI 키가 설정되지 않은 서버.
    #[error("ai unavailable")]
    AiUnavailable,
    /// AI 쪽이 잠깐 안 됨 — 조금 뒤 다시.
    #[error("ai busy")]
    AiBusy,
    /// 하루에 쓸 수 있는 만큼 다 씀.
    #[error("daily limit")]
    DailyLimit,
    /// 로그인 토큰·코드가 틀리거나 만료됨 (다시 로그인하면 됨).
    #[error("bad login")]
    BadLogin,
    /// 이 서버에 그 로그인 방식이 설정되지 않았거나, 로그인 제공자(Apple·Google·카카오·메일)에 닿지 못함.
    #[error("login unavailable")]
    LoginUnavailable,
    /// 지금 상태와 부딪힘. 코드: email_taken, login_taken, provider_linked, last_login, no_password,
    /// template_paused
    #[error("conflict: {0}")]
    Conflict(&'static str),
    /// 너무 많이 틀림 — 잠깐 뒤에 다시.
    #[error("too many attempts")]
    TooManyAttempts,
}

impl From<sqlx::Error> for ApiError {
    fn from(e: sqlx::Error) -> Self {
        ApiError::DbUnavailable(e)
    }
}

impl ApiError {
    fn parts(&self) -> (StatusCode, &'static str) {
        match self {
            ApiError::DbUnavailable(_) => (StatusCode::SERVICE_UNAVAILABLE, "db_unavailable"),
            ApiError::Internal(_) => (StatusCode::INTERNAL_SERVER_ERROR, "internal"),
            ApiError::Unauthorized => (StatusCode::UNAUTHORIZED, "unauthorized"),
            ApiError::NotFound => (StatusCode::NOT_FOUND, "not_found"),
            ApiError::BadRequest(code) => (StatusCode::BAD_REQUEST, code),
            ApiError::UnsupportedMedia => (StatusCode::UNSUPPORTED_MEDIA_TYPE, "unsupported_media"),
            ApiError::TooLarge => (StatusCode::PAYLOAD_TOO_LARGE, "too_large"),
            ApiError::InsufficientCredits => (StatusCode::PAYMENT_REQUIRED, "insufficient_credits"),
            ApiError::Forbidden(code) => (StatusCode::FORBIDDEN, code),
            ApiError::Gone => (StatusCode::GONE, "gone"),
            ApiError::AiUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "ai_unavailable"),
            ApiError::AiBusy => (StatusCode::SERVICE_UNAVAILABLE, "ai_busy"),
            ApiError::DailyLimit => (StatusCode::TOO_MANY_REQUESTS, "daily_limit"),
            ApiError::BadLogin => (StatusCode::UNAUTHORIZED, "bad_login"),
            ApiError::LoginUnavailable => (StatusCode::SERVICE_UNAVAILABLE, "login_unavailable"),
            ApiError::Conflict(code) => (StatusCode::CONFLICT, code),
            ApiError::TooManyAttempts => (StatusCode::TOO_MANY_REQUESTS, "too_many_attempts"),
        }
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        let (status, code) = self.parts();
        if status.is_server_error() {
            tracing::error!(error = ?self, code, "request failed");
        } else {
            tracing::info!(code, "request rejected");
        }
        (
            status,
            Json(json!({ "error": { "code": code, "message": code } })),
        )
            .into_response()
    }
}
