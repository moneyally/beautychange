mod common;

use uuid::Uuid;

#[tokio::test]
async fn 마이그레이션은_빈_db_에_처음부터_적용되고_두번_돌려도_그대로다() {
    let db = common::fresh_db().await;
    bc_api::db::migrate(&db)
        .await
        .expect("두 번째 적용도 문제없음");
    let tables: Vec<String> = sqlx::query_scalar(
        "SELECT table_name::text FROM information_schema.tables WHERE table_schema = current_schema() ORDER BY 1",
    )
    .fetch_all(&db)
    .await
    .unwrap();
    for t in [
        "ai_jobs",
        "apple_tokens",
        "content_packs",
        "credit_ledger",
        "entitlements",
        "events",
        "identities",
        "outbox",
        "pro_credit_periods",
        "remote_config",
        "users",
    ] {
        assert!(tables.iter().any(|x| x == t), "{t} 표가 없음: {tables:?}");
    }
}

#[tokio::test]
async fn 새_줄의_id_는_uuidv7_이다() {
    let db = common::fresh_db().await;
    let id: Uuid = sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(id.get_version_num(), 7, "UUIDv7 이어야 함 (ADR 0009)");
}

#[tokio::test]
async fn 같은_idem_key_로_크레딧을_두번_쌓을_수_없다() {
    let db = common::fresh_db().await;
    let uid: Uuid = sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(&db)
        .await
        .unwrap();
    let add = |key: &'static str| {
        sqlx::query("INSERT INTO credit_ledger (user_id, delta, reason, idem_key) VALUES ($1, 10, 'purchase', $2)")
            .bind(uid)
            .bind(key)
    };
    add("pay-1").execute(&db).await.unwrap();
    assert!(
        add("pay-1").execute(&db).await.is_err(),
        "같은 결제를 두 번 넣으면 막혀야 함"
    );
    let zero = sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, idem_key) VALUES ($1, 0, 'x', 'z')",
    )
    .bind(uid)
    .execute(&db)
    .await;
    assert!(zero.is_err(), "0 크레딧 줄은 의미 없음 — 막혀야 함");
}

#[tokio::test]
async fn 이벤트는_날짜로_나눈_표에_들어간다() {
    let db = common::fresh_db().await;
    sqlx::query("INSERT INTO events (name) VALUES ('app_open')")
        .execute(&db)
        .await
        .unwrap();
    let n: i64 = sqlx::query_scalar("SELECT count(*) FROM events_default")
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(n, 1);
}
