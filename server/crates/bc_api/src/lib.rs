//! bc_api — 뷰티체인지 서버 (docs/architecture/PLATFORM.md, ADR 0008).
//!
//! 한 프로그램 안에 모듈로 나눈다. 모듈끼리는 이 크레이트가 내보내는 함수·트레잇으로만 부르고,
//! 남의 표를 직접 조회하지 않는다 (나중에 모듈을 서버로 떼어 낼 수 있게).
//! 지금(S1)은 상태 확인과 작업 줄만 있다. 계정·결제·크레딧·콘텐츠는 S6~S7 에서.

pub mod config;
pub mod db;
pub mod error;
pub mod health;
pub mod jobs;

use axum::{Router, routing::get};
use sqlx::PgPool;

/// 요청 처리에 같이 들고 다니는 것.
#[derive(Clone)]
pub struct AppState {
    pub db: PgPool,
    pub version: &'static str,
}

/// 모든 경로. 버전은 경로에 (`/v1/…`, ADR 0010).
pub fn router(state: AppState) -> Router {
    Router::new()
        .route("/v1/health", get(health::health))
        .with_state(state)
}
