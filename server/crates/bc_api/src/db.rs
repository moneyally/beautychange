//! DB 연결과 마이그레이션. 구조 변경은 `server/migrations/` 파일로만 (ADR 0008).

use sqlx::{PgPool, postgres::PgPoolOptions};
use std::time::Duration;

/// 저장소에 들어 있는 마이그레이션 (컴파일할 때 파일을 묶음).
pub static MIGRATOR: sqlx::migrate::Migrator = sqlx::migrate!("../../migrations");

pub async fn connect(url: &str, max: u32) -> Result<PgPool, sqlx::Error> {
    PgPoolOptions::new()
        .max_connections(max)
        .acquire_timeout(Duration::from_secs(5))
        .connect(url)
        .await
}

pub async fn migrate(pool: &PgPool) -> Result<(), sqlx::migrate::MigrateError> {
    MIGRATOR.run(pool).await
}
