//! bc_api — 뷰티체인지 서버 (docs/architecture/PLATFORM.md, ADR 0008).
//!
//! 한 프로그램 안에 모듈로 나눈다. 모듈끼리는 이 크레이트가 내보내는 함수·트레잇으로만 부르고,
//! 남의 표를 직접 조회하지 않는다 (나중에 모듈을 서버로 떼어 낼 수 있게).
//! 지금: 상태 확인, 작업 줄, 기기 토큰, 크레딧 원장, AI 템플릿(ADR 0014), AI 결과 신고(ADR 0022),
//! RevenueCat 웹훅(크레딧 구매·환불·PRO 상태, ADR 0025), 계정(Apple·Google 로그인·계정 삭제, ADR 0026),
//! 원격 설정(설계서 11.3), 견본 사진(ADR 0043), 분석 이벤트(ADR 0047).

pub mod account;
pub mod ai;
pub mod auth;
pub mod config;
pub mod credits;
pub mod db;
pub mod error;
pub mod events;
pub mod filters;
pub mod health;
pub mod jobs;
pub mod limits;
pub mod manage;
pub mod password;
pub mod plans;
pub mod pro_credits;
pub mod remote_config;
pub mod revenuecat;
pub mod samples;
pub mod storage;

use axum::{
    Extension, Router,
    extract::DefaultBodyLimit,
    routing::{delete, get, post, put},
};
use sqlx::PgPool;
use std::sync::Arc;

/// 요청 처리에 같이 들고 다니는 것.
#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub version: &'static str,
    /// OpenAI 키가 없으면 None → AI 경로는 503 ai_unavailable.
    pub ai: Option<Arc<ai::AiService>>,
    /// 새 기기에 주는 크레딧 (BC_FREE_CREDITS, 기본 0).
    pub free_credits: i64,
    /// 운영자 토큰의 sha256 (BC_ADMIN_TOKEN). 없으면 /v1/admin 경로는 404.
    pub admin_token_hash: Option<Vec<u8>>,
    /// RevenueCat 웹훅 (BC_REVENUECAT_AUTH). 없으면 /v1/webhooks/revenuecat 은 404.
    pub revenuecat: Option<Arc<revenuecat::Settings>>,
    /// 로그인 방식 (BC_GOOGLE_CLIENT_IDS, BC_APPLE_*). 없으면 로그인 경로는 503 login_unavailable.
    pub accounts: Option<Arc<account::Accounts>>,
    /// 비밀번호 찾기 메일. 없으면 찾기를 끈다.
    pub mailer: Option<Arc<password::Mailer>>,
    /// 서버 디스크 폴더 (ADR 0043). 여기로는 공개 견본(`media/…`)만 읽고 쓴다 — AI 사진은 `ai` 가 암호화해서.
    pub media: Arc<dyn storage::Storage>,
}

/// 모든 경로. 버전은 경로에 (`/v1/…`, ADR 0010).
pub fn router(state: AppState) -> Router {
    // 사진 2장 + 글자 칸. 템플릿 목록의 한 장 상한 × 2 에 여유를 둔다.
    let upload_limit = ai::templates::catalog().max_input_bytes * 2 + 1_000_000;
    Router::new()
        .route("/v1/health", get(health::health))
        .route("/v1/config", get(remote_config::get_config))
        .route(
            "/v1/admin/config/{key}",
            put(remote_config::admin_set).delete(remote_config::admin_reset),
        )
        .route(
            "/v1/events",
            post(events::collect).layer(DefaultBodyLimit::max(events::BODY_MAX)),
        )
        .route("/v1/samples", get(samples::list))
        .route("/v1/media/{file}", get(samples::file))
        .route(
            "/v1/admin/samples/{id}",
            put(samples::admin_put).delete(samples::admin_delete),
        )
        .route("/v1/filters", get(filters::list))
        .route("/v1/luts/{file}", get(filters::lut))
        .route(
            "/v1/admin/luts/{file}",
            put(filters::admin_put_lut).layer(DefaultBodyLimit::max(filters::LUT_MAX_BYTES + 1)),
        )
        .route("/v1/admin/filters", put(filters::admin_put_manifest))
        .route("/v1/devices", post(ai::http::create_device))
        .route("/v1/me", get(account::me).delete(account::delete_me))
        .route("/v1/auth/google", post(account::login_google))
        .route("/v1/auth/apple", post(account::login_apple))
        .route("/v1/auth/kakao", post(account::login_kakao))
        .route("/v1/auth/options", get(password::options))
        .route("/v1/auth/password/signup", post(password::signup))
        .route("/v1/auth/password/login", post(password::login))
        .route("/v1/auth/password/reset/start", post(password::reset_start))
        .route(
            "/v1/auth/password/reset/finish",
            post(password::reset_finish),
        )
        .route("/v1/auth/password/change", post(password::change))
        .route("/v1/auth/logout", post(account::logout))
        .route("/v1/account", get(manage::get))
        .route(
            "/v1/account/logins/{provider}",
            post(manage::add_login).delete(manage::remove_login),
        )
        .route("/v1/account/devices", delete(manage::remove_other_devices))
        .route("/v1/account/devices/{id}", delete(manage::remove_device))
        .route(
            "/v1/ai/jobs",
            post(ai::http::create_job).layer(DefaultBodyLimit::max(upload_limit)),
        )
        .route("/v1/ai/jobs/{id}", get(ai::http::job))
        .route("/v1/ai/jobs/{id}/cancel", post(ai::http::cancel))
        .route("/v1/ai/jobs/{id}/results/{n}", get(ai::http::result))
        .route(
            "/v1/ai/jobs/{id}/results/{n}/report",
            post(ai::http::report),
        )
        .route(
            "/v1/ai/effects",
            post(ai::http::effect).layer(DefaultBodyLimit::max(16 * 1024)),
        )
        .route("/v1/ai/reports", get(ai::http::my_reports))
        .route("/v1/ai/templates/popular", get(ai::http::popular))
        .route("/v1/admin/ai/reports", get(ai::http::admin_reports))
        .route("/v1/admin/ai/usage", get(ai::http::admin_usage))
        .route(
            "/v1/admin/ai/reports/{id}",
            post(ai::http::admin_report_status),
        )
        .route(
            "/v1/admin/ai/templates/{template}/reports",
            post(ai::http::admin_template_reports),
        )
        .route("/v1/webhooks/revenuecat", post(revenuecat::webhook))
        .layer(Extension(Arc::new(limits::Limits::default())))
        .with_state(state)
}
