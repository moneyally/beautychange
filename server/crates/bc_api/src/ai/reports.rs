//! AI 결과 신고 (ADR 0022, openapi.yaml /v1/ai/jobs/{id}/results/{n}/report, /v1/admin/ai/reports).
//!
//! - 사용자는 자기 작업의 결과 한 장을 이유와 함께 신고한다. 같은 장을 두 번 신고해도 한 줄 (마지막 이유로 고침).
//! - 신고한 장은 그 사용자에게 다시 내주지 않는다 (`AiService::result` 가 410).
//! - 운영자 목록·처리는 `BC_ADMIN_TOKEN` 이 있을 때만 열린다 (없으면 404 — 있는지조차 알리지 않는다).

use crate::{AppState, ai::AiService, error::ApiError};
use axum::{extract::FromRequestParts, http::request::Parts};
use chrono::{DateTime, Utc};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use uuid::Uuid;

/// 신고 이유. 앱 문구(aiReportReason*)와 같은 순서.
pub const REASONS: &[&str] = &["sexual", "violent", "hateful", "minor", "likeness", "other"];
pub const STATUSES: &[&str] = &["open", "reviewed", "actioned", "dismissed"];
pub const NOTE_MAX: usize = 500;

#[derive(Deserialize)]
pub struct NewReport {
    pub reason: String,
    #[serde(default)]
    pub note: Option<String>,
}

#[derive(Serialize, sqlx::FromRow)]
pub struct ReportRow {
    pub id: Uuid,
    pub job_id: Uuid,
    pub result_n: i32,
    pub reason: String,
    pub note: Option<String>,
    pub template: String,
    pub status: String,
    pub created_at: DateTime<Utc>,
}

impl AiService {
    /// 결과 한 장 신고. 남의 작업이거나 없는 장이면 404.
    pub async fn report(
        &self,
        user: Uuid,
        id: Uuid,
        n: u32,
        req: NewReport,
    ) -> Result<Uuid, ApiError> {
        if !REASONS.contains(&req.reason.as_str()) {
            return Err(ApiError::BadRequest("bad_reason"));
        }
        let note = req
            .note
            .map(|s| s.trim().to_string())
            .filter(|s| !s.is_empty());
        if note.as_ref().is_some_and(|s| s.chars().count() > NOTE_MAX) {
            return Err(ApiError::BadRequest("note_too_long"));
        }
        // 결과 사진이 24시간 뒤 지워져도(저장해 둔 사진으로) 신고는 받는다 — 작업 기록은 남아 있다.
        let row: Option<(serde_json::Value, Option<i32>)> = sqlx::query_as(
            "SELECT payload, result_count FROM ai_jobs
             WHERE id = $1 AND user_id = $2 AND kind = $3 AND status = 'done'",
        )
        .bind(id)
        .bind(user)
        .bind(super::JOB_KIND)
        .fetch_optional(&self.db)
        .await?;
        let (payload, count) = row.ok_or(ApiError::NotFound)?;
        if n >= count.unwrap_or(0).max(0) as u32 {
            return Err(ApiError::NotFound);
        }
        let template = payload["template"].as_str().unwrap_or_default().to_string();
        let name = template.clone();
        let report: Uuid = sqlx::query_scalar(
            "INSERT INTO ai_reports (job_id, user_id, result_n, reason, note, template)
             VALUES ($1, $2, $3, $4, $5, $6)
             ON CONFLICT (job_id, result_n, user_id)
             DO UPDATE SET reason = EXCLUDED.reason, note = EXCLUDED.note
             RETURNING id",
        )
        .bind(id)
        .bind(user)
        .bind(n as i32)
        .bind(&req.reason)
        .bind(note)
        .bind(template)
        .fetch_one(&self.db)
        .await?;
        tracing::info!(report = %report, reason = %req.reason, "ai result reported");
        if paused(&self.db).await?.contains(&name) {
            tracing::warn!(template = %name, "신고가 쌓여 템플릿을 멈췄어요 — /v1/admin/ai/reports 확인");
        }
        Ok(report)
    }

    /// 이 사용자가 신고한 장인가.
    pub async fn reported(&self, user: Uuid, id: Uuid, n: u32) -> Result<bool, ApiError> {
        Ok(sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM ai_reports WHERE job_id = $1 AND user_id = $2 AND result_n = $3)",
        )
        .bind(id)
        .bind(user)
        .bind(n as i32)
        .fetch_one(&self.db)
        .await?)
    }
}

/// 사용자가 볼 자기 신고 한 줄. 운영자 메모·다른 사람 신고는 없다.
#[derive(Serialize, sqlx::FromRow)]
pub struct MyReportRow {
    pub id: Uuid,
    pub job_id: Uuid,
    pub result_n: i32,
    pub reason: String,
    pub template: String,
    pub status: String,
    pub created_at: DateTime<Utc>,
}

/// 내 신고 목록 (새것부터, 최대 100줄). 나 탭 '신고 내역'이 처리 상태를 보여 준다.
pub async fn mine(db: &sqlx::PgPool, user: Uuid) -> Result<Vec<MyReportRow>, ApiError> {
    Ok(sqlx::query_as(
        "SELECT id, job_id, result_n, reason, template, status, created_at
         FROM ai_reports WHERE user_id = $1 ORDER BY created_at DESC, id DESC LIMIT 100",
    )
    .bind(user)
    .fetch_all(db)
    .await?)
}

/// 운영자 목록 (오래된 것부터, 최대 200줄).
pub async fn list(db: &sqlx::PgPool, status: &str) -> Result<Vec<ReportRow>, ApiError> {
    if !STATUSES.contains(&status) {
        return Err(ApiError::BadRequest("bad_status"));
    }
    Ok(sqlx::query_as(
        "SELECT id, job_id, result_n, reason, note, template, status, created_at
         FROM ai_reports WHERE status = $1 ORDER BY created_at LIMIT 200",
    )
    .bind(status)
    .fetch_all(db)
    .await?)
}

/// 템플릿별 열린 신고 수 — 신고가 몰리는 템플릿을 찾는다.
pub async fn open_by_template(db: &sqlx::PgPool) -> Result<Vec<(String, i64)>, ApiError> {
    Ok(sqlx::query_as(
        "SELECT template, count(*) FROM ai_reports WHERE status = 'open'
         GROUP BY template ORDER BY count(*) DESC, template",
    )
    .fetch_all(db)
    .await?)
}

/// 이만큼 다른 사람이 신고하고, 최근 쓴 사람의 [PAUSE_SHARE]분의 1 도 넘으면 멈춘다.
pub const PAUSE_REPORTERS: i64 = 5;
pub const PAUSE_SHARE: i64 = 20;
/// 성적·미성년 신고는 비율과 상관없이 이만큼이면 멈춘다.
pub const PAUSE_SEVERE: i64 = 3;
const PAUSE_USERS_DAYS: i32 = 30;

/// 신고가 쌓여 잠시 멈춘 템플릿 (ADR 0058). 운영자가 신고를 처리하면(open 이 아니게 되면) 저절로 다시 열린다.
/// 신고는 크레딧을 쓰고 결과를 받은 사람만 할 수 있고, 여러 번 해도 한 사람으로 센다.
/// 사용자가 할 말을 직접 적는 템플릿(말로 고치기)은 결과가 템플릿 탓이 아니라서 뺀다.
pub async fn paused(db: &sqlx::PgPool) -> Result<Vec<String>, ApiError> {
    let rows: Vec<(String, i64, i64, i64)> = sqlx::query_as(
        "SELECT r.template, count(DISTINCT r.user_id),
                count(DISTINCT r.user_id) FILTER (WHERE r.reason IN ('sexual', 'minor')),
                (SELECT count(DISTINCT j.user_id) FROM ai_jobs j
                  WHERE j.status = 'done' AND j.payload->>'template' = r.template
                    AND j.created_at > now() - make_interval(days => $1))
         FROM ai_reports r WHERE r.status = 'open'
         GROUP BY r.template HAVING count(DISTINCT r.user_id) >= $2 ORDER BY r.template",
    )
    .bind(PAUSE_USERS_DAYS)
    .bind(PAUSE_REPORTERS.min(PAUSE_SEVERE))
    .fetch_all(db)
    .await?;
    let catalog = &super::templates::catalog().templates;
    Ok(rows
        .into_iter()
        .filter(|(id, reporters, severe, users)| {
            catalog.get(id).is_some_and(|t| !t.prompt_required)
                && (*severe >= PAUSE_SEVERE
                    || (*reporters >= PAUSE_REPORTERS && reporters * PAUSE_SHARE >= *users))
        })
        .map(|r| r.0)
        .collect())
}

/// 운영자: 한 템플릿의 열린 신고를 모두 같은 상태로. 바꾼 줄 수.
pub async fn set_template_status(
    db: &sqlx::PgPool,
    template: &str,
    status: &str,
) -> Result<u64, ApiError> {
    if !STATUSES.contains(&status) || status == "open" {
        return Err(ApiError::BadRequest("bad_status"));
    }
    Ok(sqlx::query(
        "UPDATE ai_reports SET status = $2, reviewed_at = now()
         WHERE template = $1 AND status = 'open'",
    )
    .bind(template)
    .bind(status)
    .execute(db)
    .await?
    .rows_affected())
}

/// 운영자 처리.
pub async fn set_status(db: &sqlx::PgPool, id: Uuid, status: &str) -> Result<(), ApiError> {
    if !STATUSES.contains(&status) || status == "open" {
        return Err(ApiError::BadRequest("bad_status"));
    }
    let n = sqlx::query("UPDATE ai_reports SET status = $2, reviewed_at = now() WHERE id = $1")
        .bind(id)
        .bind(status)
        .execute(db)
        .await?
        .rows_affected();
    if n == 0 {
        return Err(ApiError::NotFound);
    }
    Ok(())
}

/// 운영자 토큰 (`BC_ADMIN_TOKEN`). 해시끼리 끝까지 비교한다 (길이·앞부분으로 새지 않게).
pub fn admin_hash(token: &str) -> Vec<u8> {
    Sha256::digest(token.as_bytes()).to_vec()
}

pub struct AdminAuth;

impl FromRequestParts<AppState> for AdminAuth {
    type Rejection = ApiError;

    async fn from_request_parts(parts: &mut Parts, state: &AppState) -> Result<Self, ApiError> {
        // 운영자 토큰이 없는 서버는 이 경로가 없는 것처럼.
        let want = state.admin_token_hash.as_ref().ok_or(ApiError::NotFound)?;
        let got = parts
            .headers
            .get(axum::http::header::AUTHORIZATION)
            .and_then(|v| v.to_str().ok())
            .and_then(|v| v.strip_prefix("Bearer "))
            .map(|t| admin_hash(t.trim()))
            .ok_or(ApiError::Unauthorized)?;
        let same = got.len() == want.len()
            && got.iter().zip(want).fold(0u8, |acc, (a, b)| acc | (a ^ b)) == 0;
        if same {
            Ok(AdminAuth)
        } else {
            Err(ApiError::Unauthorized)
        }
    }
}
