//! 작업 줄 (ADR 0008). 지금은 PostgreSQL 표 `ai_jobs` + `FOR UPDATE SKIP LOCKED` + 임대(lease).
//! 커지면 NATS 로 바꾸는데, 바뀌는 곳은 [`Queue`] 구현 하나뿐이어야 한다.
//!
//! - 꺼내기(claim): 대기 중이거나 임대가 끝난 실행 중 작업을, 여러 일꾼이 동시에 꺼내도 겹치지 않게.
//! - 임대가 끝날 때까지 완료 보고가 없으면(일꾼이 죽음) 다른 일꾼이 다시 꺼냄 = 적어도 한 번 실행.
//! - 실패하면 `max_attempts` 까지 뒤로 미뤄 다시, 넘으면 failed. 임대가 끝난 작업도 그 횟수를 넘으면 꺼내지 않는다
//!   (정리 작업이 실패로 바꾸고 크레딧을 돌려준다).

use chrono::{DateTime, Utc};
use serde_json::Value;
use sqlx::PgPool;
use std::time::Duration;
use uuid::Uuid;

#[derive(Debug, Clone)]
pub struct Job {
    pub id: Uuid,
    pub kind: String,
    pub payload: Value,
    pub attempts: i32,
    pub lease_until: DateTime<Utc>,
}

#[allow(async_fn_in_trait)]
pub trait Queue {
    async fn enqueue(
        &self,
        kind: &str,
        payload: Value,
        user_id: Option<Uuid>,
    ) -> Result<Uuid, sqlx::Error>;
    async fn claim(&self, kinds: &[&str], lease: Duration) -> Result<Option<Job>, sqlx::Error>;
    /// 임대한 그 일꾼만 완료할 수 있게 lease_until 도 같이 봄 (임대가 끝나 다른 일꾼이 가져간 뒤 늦은 보고 무시).
    async fn complete(&self, job: &Job, output_key: Option<&str>) -> Result<bool, sqlx::Error>;
    async fn fail(&self, job: &Job, error: &str, retry_in: Duration) -> Result<bool, sqlx::Error>;
}

pub struct PgQueue {
    pub db: PgPool,
}

fn secs(d: Duration) -> f64 {
    d.as_secs_f64()
}

impl Queue for PgQueue {
    async fn enqueue(
        &self,
        kind: &str,
        payload: Value,
        user_id: Option<Uuid>,
    ) -> Result<Uuid, sqlx::Error> {
        sqlx::query_scalar(
            "INSERT INTO ai_jobs (kind, payload, user_id) VALUES ($1, $2, $3) RETURNING id",
        )
        .bind(kind)
        .bind(payload)
        .bind(user_id)
        .fetch_one(&self.db)
        .await
    }

    async fn claim(&self, kinds: &[&str], lease: Duration) -> Result<Option<Job>, sqlx::Error> {
        let kinds: Vec<String> = kinds.iter().map(|s| s.to_string()).collect();
        let row: Option<(Uuid, String, Value, i32, DateTime<Utc>)> = sqlx::query_as(
            "UPDATE ai_jobs j SET status = 'running', attempts = j.attempts + 1,
                    lease_until = now() + make_interval(secs => $2), updated_at = now()
             WHERE j.id = (
                 SELECT id FROM ai_jobs
                 WHERE kind = ANY($1) AND run_after <= now()
                   AND (status = 'queued'
                        OR (status = 'running' AND lease_until < now() AND attempts < max_attempts))
                 ORDER BY run_after, id
                 FOR UPDATE SKIP LOCKED
                 LIMIT 1)
             RETURNING j.id, j.kind, j.payload, j.attempts, j.lease_until",
        )
        .bind(&kinds)
        .bind(secs(lease))
        .fetch_optional(&self.db)
        .await?;
        Ok(row.map(|(id, kind, payload, attempts, lease_until)| Job {
            id,
            kind,
            payload,
            attempts,
            lease_until,
        }))
    }

    async fn complete(&self, job: &Job, output_key: Option<&str>) -> Result<bool, sqlx::Error> {
        let r = sqlx::query(
            "UPDATE ai_jobs SET status = 'done', output_key = $2, lease_until = NULL, updated_at = now()
             WHERE id = $1 AND status = 'running' AND lease_until = $3",
        )
        .bind(job.id)
        .bind(output_key)
        .bind(job.lease_until)
        .execute(&self.db)
        .await?;
        Ok(r.rows_affected() == 1)
    }

    async fn fail(&self, job: &Job, error: &str, retry_in: Duration) -> Result<bool, sqlx::Error> {
        let r = sqlx::query(
            "UPDATE ai_jobs SET
                 status = CASE WHEN attempts >= max_attempts THEN 'failed' ELSE 'queued' END,
                 run_after = now() + make_interval(secs => $3),
                 error = left($2, 500), lease_until = NULL, updated_at = now()
             WHERE id = $1 AND status = 'running' AND lease_until = $4",
        )
        .bind(job.id)
        .bind(error)
        .bind(secs(retry_in))
        .bind(job.lease_until)
        .execute(&self.db)
        .await?;
        Ok(r.rows_affected() == 1)
    }
}
