//! 크레딧 원장 (ADR 0009: 돈·크레딧은 정수, 잔액은 원장의 합).
//!
//! - 쓰기는 모두 `idem_key` 가 있어서 같은 일을 두 번 해도 한 번만 남는다 (재시도·늦은 보고에 안전).
//! - 잔액 확인과 차감은 사용자 행을 잠근 한 트랜잭션 안에서 (동시에 두 요청이 같은 잔액을 쓰지 못하게).

use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

pub async fn balance(db: &PgPool, user: Uuid) -> Result<i64, sqlx::Error> {
    sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta), 0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .fetch_one(db)
    .await
}

/// 트랜잭션 안에서 잔액을 확인하고 [amount] 를 뺀다. 모자라면 false (아무것도 안 씀).
pub async fn try_debit(
    tx: &mut PgConnection,
    user: Uuid,
    amount: i64,
    reason: &str,
    job: Uuid,
    idem_key: &str,
) -> Result<bool, sqlx::Error> {
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    let have: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta), 0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .fetch_one(&mut *tx)
    .await?;
    if have < amount {
        return Ok(false);
    }
    sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, job_id, idem_key)
         VALUES ($1, $2, $3, $4, $5) ON CONFLICT (idem_key) DO NOTHING",
    )
    .bind(user)
    .bind(-amount)
    .bind(reason)
    .bind(job)
    .bind(idem_key)
    .execute(&mut *tx)
    .await?;
    Ok(true)
}

/// 넣기 (지급·환불). 같은 [idem_key] 는 한 번만. 실제로 넣었으면 true.
pub async fn grant(
    db: &PgPool,
    user: Uuid,
    amount: i64,
    reason: &str,
    job: Option<Uuid>,
    idem_key: &str,
) -> Result<bool, sqlx::Error> {
    let r = sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, job_id, idem_key)
         VALUES ($1, $2, $3, $4, $5) ON CONFLICT (idem_key) DO NOTHING",
    )
    .bind(user)
    .bind(amount)
    .bind(reason)
    .bind(job)
    .bind(idem_key)
    .execute(db)
    .await?;
    Ok(r.rows_affected() == 1)
}
