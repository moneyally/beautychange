//! 시험마다 빈 스키마를 새로 만들어 마이그레이션을 처음부터 적용한다 (서로 안 섞이게).
//! DB 주소 = BC_TEST_DATABASE_URL (없으면 시험을 건너뛰지 않고 실패 — 몰래 통과 금지).

use sqlx::{
    PgPool,
    postgres::{PgConnectOptions, PgPoolOptions},
};
use std::str::FromStr;

pub async fn fresh_db() -> PgPool {
    let url = std::env::var("BC_TEST_DATABASE_URL")
        .expect("BC_TEST_DATABASE_URL 을 넣어 주세요 (예: postgres://bc:dev@127.0.0.1:55432/bc)");
    let schema = format!("t_{}", uuid::Uuid::now_v7().simple());
    let admin = PgPool::connect(&url).await.expect("시험 DB 연결");
    sqlx::query(sqlx::AssertSqlSafe(format!("CREATE SCHEMA {schema}")))
        .execute(&admin)
        .await
        .unwrap();
    admin.close().await;
    let opts = PgConnectOptions::from_str(&url)
        .unwrap()
        .options([("search_path", schema.as_str())]);
    let pool = PgPoolOptions::new()
        .max_connections(8)
        .connect_with(opts)
        .await
        .unwrap();
    bc_api::db::migrate(&pool).await.expect("마이그레이션");
    pool
}

/// 시험마다 새 임시 폴더를 쓰는 저장소.
#[allow(dead_code)]
pub fn media() -> std::sync::Arc<dyn bc_api::storage::Storage> {
    let dir = std::env::temp_dir().join(format!("bc_media_{}", uuid::Uuid::now_v7().simple()));
    std::sync::Arc::new(bc_api::storage::LocalStorage::new(dir))
}
