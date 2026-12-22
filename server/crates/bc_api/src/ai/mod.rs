//! AI 템플릿 (ADR 0014). 흐름:
//!
//! 1. 앱이 사진 1~2장 + 템플릿 id 를 올린다 → 사진을 저장소에 넣고, 한 트랜잭션에서 작업 줄에 넣고 크레딧을 뺀다.
//! 2. 일꾼이 작업을 꺼내 OpenAI 이미지 고치기로 결과를 만든다.
//! 3. 실패·거절이면 크레딧을 돌려준다 (원장 idem_key 로 한 번만).
//! 4. 24시간이 지나면 사진·결과를 지운다 (기록은 남김). 개인정보 처리방침 제4조.
//!
//! 프롬프트는 앱에서 받지 않는다. 템플릿 id 로 서버 목록(templates.g.json)에서 꺼내고, 사용자가 더 적은 말만 덧붙인다.

/// AI 결과 신고(이유·메모·템플릿) 보관 일수. 운영 검토·같은 문제 재발 확인용. 바꾸면 개인정보 처리방침 제4조도 고친다.
pub const REPORT_RETENTION_DAYS: i32 = 365;

pub mod crypto;
pub mod http;
pub mod openai;
pub mod popular;
pub mod reports;
pub mod storage;
pub mod templates;

use crate::{
    credits,
    error::ApiError,
    jobs::{Job, PgQueue, Queue},
};
use chrono::{Datelike, Utc};
use openai::{EditError, EditRequest, ImageEditor};
use serde_json::json;
use sqlx::PgPool;
use std::{future::Future, pin::Pin, sync::Arc, time::Duration};
use storage::{ImageKind, Storage};
use uuid::Uuid;

pub type BoxFut<'a, T> = Pin<Box<dyn Future<Output = T> + Send + 'a>>;

pub const JOB_KIND: &str = "ai.template";
/// 일꾼 임대 시간. OpenAI 요청 시간 상한(170초)보다 길게.
pub const LEASE: Duration = Duration::from_secs(200);

/// 앱이 보낸 만들기 요청 (사진은 이미 바이트로 받음).
pub struct NewJob {
    pub template: String,
    pub variants: u32,
    pub prompt: Option<String>,
    pub consent_other: bool,
    pub client_key: Option<String>,
    pub images: Vec<Vec<u8>>,
    /// 붓으로 칠한 곳 (지우기 템플릿만). PNG, 알파 0 = 고칠 곳.
    pub mask: Option<Vec<u8>>,
}

#[derive(Debug, Clone, serde::Serialize)]
pub struct JobView {
    pub id: Uuid,
    pub template: String,
    pub status: String,
    pub variants: u32,
    pub credits: i64,
    /// 다 만들었고 아직 지우지 않았으면 결과 장 수.
    pub results: u32,
    /// blocked (안전 정책 거절) | failed. 실패하면 크레딧은 돌려받았다.
    pub error: Option<&'static str>,
    pub expired: bool,
}

pub struct AiService {
    pub db: PgPool,
    pub storage: Arc<dyn Storage>,
    pub editor: Arc<dyn ImageEditor>,
    /// 사진·결과를 서버에 두는 시간 (BC_AI_RETENTION_HOURS, 기본 24). 개인정보 처리방침과 같아야 한다.
    pub retention_hours: i32,
}

/// view 가 읽는 한 줄.
type ViewRow = (
    serde_json::Value,
    String,
    i64,
    Option<i32>,
    Option<String>,
    bool,
);

fn key_in(job: Uuid, i: usize, kind: ImageKind) -> String {
    format!("ai/{}/in_{i}.{}", job.simple(), kind.ext())
}

fn key_mask(job: Uuid) -> String {
    format!("ai/{}/mask.png", job.simple())
}

fn key_out(job: Uuid, i: u32) -> String {
    format!("ai/{}/out_{i}.png", job.simple())
}

fn prefix(job: Uuid) -> String {
    format!("ai/{}", job.simple())
}

/// 앱과 같은 셈: 출생연도로 가장 어린 나이를 잡아 14 미만이면 미성년 보호.
pub fn is_under14(birth_year: Option<i32>, year: i32) -> bool {
    birth_year.is_some_and(|y| year - y - 1 < 14)
}

impl AiService {
    /// 요청 검사 → 사진 저장 → (한 트랜잭션) 작업 넣기 + 크레딧 빼기. 같은 client_key 면 앞 작업을 돌려준다.
    pub async fn create(&self, user: Uuid, req: NewJob) -> Result<Uuid, ApiError> {
        let cat = templates::catalog();
        let t = cat
            .templates
            .get(&req.template)
            .ok_or(ApiError::BadRequest("bad_template"))?;
        if req.variants == 0 || req.variants > cat.max_variants {
            return Err(ApiError::BadRequest("bad_variants"));
        }
        let extra = req
            .prompt
            .as_deref()
            .map(templates::clean)
            .filter(|s| !s.is_empty());
        if t.prompt_required && extra.is_none() {
            return Err(ApiError::BadRequest("prompt_required"));
        }
        if let Some(e) = &extra {
            if !t.custom_prompt {
                return Err(ApiError::BadRequest("prompt_not_allowed"));
            }
            if e.chars().count() > cat.prompt_max_chars {
                return Err(ApiError::BadRequest("prompt_too_long"));
            }
        }
        if req.images.len() < t.inputs {
            return Err(ApiError::BadRequest("missing_image"));
        }
        if req.images.len() > t.inputs {
            return Err(ApiError::BadRequest("too_many_images"));
        }
        if t.needs_other_consent() && !req.consent_other {
            return Err(ApiError::BadRequest("consent_required"));
        }
        match (&req.mask, t.mask) {
            (None, true) => return Err(ApiError::BadRequest("mask_required")),
            (Some(_), false) => return Err(ApiError::BadRequest("mask_not_allowed")),
            (Some(m), true) => {
                let first = req.images.first().and_then(|b| templates::png_size(b));
                if !templates::mask_ok(m, first) {
                    return Err(ApiError::BadRequest("bad_mask"));
                }
            }
            (None, false) => {}
        }
        let mut kinds = Vec::with_capacity(req.images.len());
        for img in &req.images {
            if img.len() > cat.max_input_bytes {
                return Err(ApiError::TooLarge);
            }
            kinds.push(ImageKind::sniff(img).ok_or(ApiError::UnsupportedMedia)?);
        }
        let client_key = req
            .client_key
            .as_deref()
            .map(str::trim)
            .filter(|k| !k.is_empty() && k.len() <= 64)
            .map(str::to_string);

        let (birth_year, guardian): (Option<i32>, Option<chrono::DateTime<Utc>>) =
            sqlx::query_as("SELECT birth_year, guardian_consent_at FROM users WHERE id = $1")
                .bind(user)
                .fetch_one(&self.db)
                .await?;
        if is_under14(birth_year, Utc::now().year()) {
            if guardian.is_none() {
                return Err(ApiError::Forbidden("guardian_required"));
            }
            if t.minor_hidden {
                return Err(ApiError::Forbidden("minor_restricted"));
            }
        }

        if let Some(k) = &client_key
            && let Some(id) = self.find_by_client_key(user, k).await?
        {
            return Ok(id);
        }

        let id = Uuid::now_v7();
        for (i, (img, kind)) in req.images.iter().zip(&kinds).enumerate() {
            self.storage.put(&key_in(id, i, *kind), img).await?;
        }
        if let Some(m) = &req.mask {
            self.storage.put(&key_mask(id), m).await?;
        }
        match self
            .insert_and_charge(
                user,
                id,
                &req,
                t.credits,
                &kinds,
                extra,
                client_key.as_deref(),
            )
            .await
        {
            Ok(Some(job)) if job == id => Ok(id),
            Ok(Some(existing)) => {
                // 같은 client_key 가 동시에 두 번 왔다. 늦게 온 쪽 사진은 지운다.
                self.storage.delete_prefix(&prefix(id)).await?;
                Ok(existing)
            }
            Ok(None) => {
                self.storage.delete_prefix(&prefix(id)).await?;
                Err(ApiError::InsufficientCredits)
            }
            Err(e) => {
                let _ = self.storage.delete_prefix(&prefix(id)).await;
                Err(e)
            }
        }
    }

    async fn find_by_client_key(&self, user: Uuid, key: &str) -> Result<Option<Uuid>, sqlx::Error> {
        sqlx::query_scalar("SELECT id FROM ai_jobs WHERE user_id = $1 AND client_key = $2")
            .bind(user)
            .bind(key)
            .fetch_optional(&self.db)
            .await
    }

    /// Some(새 id 또는 같은 client_key 의 앞 작업 id) · None = 크레딧 모자람.
    #[allow(clippy::too_many_arguments)]
    async fn insert_and_charge(
        &self,
        user: Uuid,
        id: Uuid,
        req: &NewJob,
        unit: i64,
        kinds: &[ImageKind],
        extra: Option<String>,
        client_key: Option<&str>,
    ) -> Result<Option<Uuid>, ApiError> {
        let cost = unit * i64::from(req.variants);
        let mut tx = self.db.begin().await?;
        // 사용자 줄을 맨 먼저 잠근다. 작업 INSERT 가 외래 키로 약한 잠금을 먼저 잡고 차감에서 강한 잠금으로
        // 올리면, 동시에 온 두 요청이 서로를 기다리는 교착이 생긴다 (시험이 잡은 실제 버그).
        sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
            .bind(user)
            .execute(&mut *tx)
            .await?;
        let payload = json!({
            "template": req.template,
            "variants": req.variants,
            "prompt": extra,
            "inputs": kinds.iter().map(|k| k.ext()).collect::<Vec<_>>(),
            "mask": req.mask.is_some(),
        });
        let inserted: Option<Uuid> = sqlx::query_scalar(
            "INSERT INTO ai_jobs (id, kind, payload, user_id, credits, client_key, input_key, expires_at)
             VALUES ($1, $2, $3, $4, $5, $6, $7, now() + make_interval(hours => $8))
             ON CONFLICT (user_id, client_key) WHERE client_key IS NOT NULL DO NOTHING
             RETURNING id",
        )
        .bind(id)
        .bind(JOB_KIND)
        .bind(payload)
        .bind(user)
        .bind(cost)
        .bind(client_key)
        .bind(prefix(id))
        .bind(self.retention_hours)
        .fetch_optional(&mut *tx)
        .await?;
        if inserted.is_none() {
            tx.rollback().await?;
            let existing = self
                .find_by_client_key(user, client_key.unwrap_or_default())
                .await?
                .ok_or_else(|| anyhow::anyhow!("client_key 충돌인데 앞 작업이 없어요"))?;
            return Ok(Some(existing));
        }
        let ok = credits::try_debit(
            &mut tx,
            user,
            cost,
            "ai_template",
            id,
            &format!("job:{id}:debit"),
        )
        .await?;
        if !ok {
            tx.rollback().await?;
            return Ok(None);
        }
        tx.commit().await?;
        Ok(Some(id))
    }

    pub async fn view(&self, user: Uuid, id: Uuid) -> Result<JobView, ApiError> {
        let row: Option<ViewRow> = sqlx::query_as(
            "SELECT payload, status, credits, result_count, error,
                        (purged_at IS NOT NULL OR expires_at < now())
                 FROM ai_jobs WHERE id = $1 AND user_id = $2 AND kind = $3",
        )
        .bind(id)
        .bind(user)
        .bind(JOB_KIND)
        .fetch_optional(&self.db)
        .await?;
        let (payload, status, credits, results, error, expired) = row.ok_or(ApiError::NotFound)?;
        let done = status == "done";
        Ok(JobView {
            id,
            template: payload["template"].as_str().unwrap_or_default().to_string(),
            variants: payload["variants"].as_u64().unwrap_or(1) as u32,
            credits,
            results: if done && !expired {
                results.unwrap_or(0).max(0) as u32
            } else {
                0
            },
            error: match (status.as_str(), error.as_deref()) {
                ("failed", Some("blocked")) => Some("blocked"),
                ("failed", _) => Some("failed"),
                _ => None,
            },
            expired,
            status,
        })
    }

    /// 결과 한 장 (PNG).
    pub async fn result(&self, user: Uuid, id: Uuid, n: u32) -> Result<Vec<u8>, ApiError> {
        let v = self.view(user, id).await?;
        if v.expired {
            return Err(ApiError::Gone);
        }
        if v.status != "done" || n >= v.results {
            return Err(ApiError::NotFound);
        }
        // 신고한 결과는 그 사용자에게 다시 내주지 않는다 (ADR 0022).
        if self.reported(user, id, n).await? {
            return Err(ApiError::Gone);
        }
        self.storage
            .get(&key_out(id, n))
            .await?
            .ok_or(ApiError::Gone)
    }

    /// 일꾼 한 번. 꺼낼 작업이 없으면 false.
    pub async fn work_once(&self) -> anyhow::Result<bool> {
        let q = PgQueue {
            db: self.db.clone(),
        };
        let Some(job) = q.claim(&[JOB_KIND], LEASE).await? else {
            return Ok(false);
        };
        match self.run(&job).await {
            Ok(images) => {
                for (i, img) in images.iter().enumerate() {
                    self.storage.put(&key_out(job.id, i as u32), img).await?;
                }
                sqlx::query(
                    "UPDATE ai_jobs SET result_count = $2 WHERE id = $1 AND lease_until = $3",
                )
                .bind(job.id)
                .bind(images.len() as i32)
                .bind(job.lease_until)
                .execute(&self.db)
                .await?;
                q.complete(&job, Some(&prefix(job.id))).await?;
            }
            Err(EditError::Transient(msg)) => {
                let wait = Duration::from_secs(15 * u64::from(job.attempts.max(1) as u32));
                q.fail(&job, &msg, wait).await?;
                self.refund_if_failed(job.id).await?;
            }
            Err(e) => {
                let code = if e == EditError::Blocked {
                    "blocked".to_string()
                } else {
                    e.to_string()
                };
                sqlx::query(
                    "UPDATE ai_jobs SET status = 'failed', error = left($2, 500), lease_until = NULL,
                            updated_at = now()
                     WHERE id = $1 AND status = 'running' AND lease_until = $3",
                )
                .bind(job.id)
                .bind(code)
                .bind(job.lease_until)
                .execute(&self.db)
                .await?;
                self.refund_if_failed(job.id).await?;
            }
        }
        Ok(true)
    }

    async fn run(&self, job: &Job) -> Result<Vec<Vec<u8>>, EditError> {
        let cat = templates::catalog();
        let p = &job.payload;
        let t = p["template"]
            .as_str()
            .and_then(|id| cat.templates.get(id))
            .ok_or_else(|| EditError::Fatal("템플릿이 없어요".into()))?;
        let exts: Vec<&str> = p["inputs"]
            .as_array()
            .map(|a| a.iter().filter_map(|v| v.as_str()).collect())
            .unwrap_or_default();
        let mut images = Vec::with_capacity(exts.len());
        for (i, ext) in exts.iter().enumerate() {
            let kind = match *ext {
                "png" => ImageKind::Png,
                "jpg" => ImageKind::Jpeg,
                "webp" => ImageKind::Webp,
                _ => return Err(EditError::Fatal("모르는 사진 형식".into())),
            };
            let bytes = self
                .storage
                .get(&key_in(job.id, i, kind))
                .await
                .map_err(|e| EditError::Transient(e.to_string()))?
                .ok_or_else(|| EditError::Fatal("사진이 지워졌어요".into()))?;
            images.push((bytes, kind.mime()));
        }
        if images.len() != t.inputs {
            return Err(EditError::Fatal("사진 수가 템플릿과 달라요".into()));
        }
        let first = images.first().and_then(|(b, _)| templates::png_size(b));
        let mask = if p["mask"].as_bool().unwrap_or(false) {
            Some(
                self.storage
                    .get(&key_mask(job.id))
                    .await
                    .map_err(|e| EditError::Transient(e.to_string()))?
                    .ok_or_else(|| EditError::Fatal("칠한 곳이 지워졌어요".into()))?,
            )
        } else {
            None
        };
        if t.mask && mask.is_none() {
            return Err(EditError::Fatal("지우기 작업에 칠한 곳이 없어요".into()));
        }
        self.editor
            .edit(EditRequest {
                model: cat.model.clone(),
                prompt: templates::final_prompt(t, p["prompt"].as_str()),
                size: templates::output_size(t, first),
                quality: cat.quality.clone(),
                n: p["variants"].as_u64().unwrap_or(1) as u32,
                images,
                mask,
            })
            .await
    }

    /// 실패로 끝났으면 크레딧을 돌려준다. 몇 번 불러도 한 번만.
    pub async fn refund_if_failed(&self, id: Uuid) -> Result<(), sqlx::Error> {
        let row: Option<(Uuid, i64)> = sqlx::query_as(
            "SELECT j.user_id, j.credits FROM ai_jobs j JOIN users u ON u.id = j.user_id
             WHERE j.id = $1 AND j.status = 'failed' AND j.credits > 0 AND u.deleted_at IS NULL",
        )
        .bind(id)
        .fetch_optional(&self.db)
        .await?;
        if let Some((user, amount)) = row {
            credits::grant(
                &self.db,
                user,
                amount,
                "ai_refund",
                Some(id),
                &format!("job:{id}:refund"),
            )
            .await?;
        }
        Ok(())
    }

    /// 주기 정리: 임대가 끝난 채 시도를 다 쓴 작업은 실패로 + 환불, 실패 작업 환불 확인, 24시간 지난 사진 삭제,
    /// [REPORT_RETENTION_DAYS]일 지난 신고 삭제 (개인정보 처리방침 제4조).
    pub async fn sweep(&self) -> anyhow::Result<u64> {
        sqlx::query("DELETE FROM ai_reports WHERE created_at < now() - make_interval(days => $1)")
            .bind(REPORT_RETENTION_DAYS)
            .execute(&self.db)
            .await?;
        sqlx::query(
            "UPDATE ai_jobs SET status = 'failed', error = 'lease expired', lease_until = NULL, updated_at = now()
             WHERE kind = $1 AND status = 'running' AND lease_until < now() AND attempts >= max_attempts",
        )
        .bind(JOB_KIND)
        .execute(&self.db)
        .await?;
        let failed: Vec<Uuid> = sqlx::query_scalar(
            "SELECT j.id FROM ai_jobs j
             WHERE j.kind = $1 AND j.status = 'failed' AND j.credits > 0 AND j.user_id IS NOT NULL
               -- 지운 계정에는 돌려주지 않는다 (남은 크레딧은 삭제 때 0, ADR 0026)
               AND EXISTS (SELECT 1 FROM users u WHERE u.id = j.user_id AND u.deleted_at IS NULL)
               AND NOT EXISTS (SELECT 1 FROM credit_ledger c WHERE c.idem_key = 'job:' || j.id || ':refund')",
        )
        .bind(JOB_KIND)
        .fetch_all(&self.db)
        .await?;
        for id in failed {
            self.refund_if_failed(id).await?;
        }
        let expired: Vec<Uuid> = sqlx::query_scalar(
            "SELECT id FROM ai_jobs WHERE kind = $1 AND purged_at IS NULL AND expires_at < now()
             ORDER BY expires_at LIMIT 500",
        )
        .bind(JOB_KIND)
        .fetch_all(&self.db)
        .await?;
        let mut purged = 0;
        for id in expired {
            self.storage.delete_prefix(&prefix(id)).await?;
            sqlx::query("UPDATE ai_jobs SET purged_at = now(), input_key = NULL, output_key = NULL WHERE id = $1")
                .bind(id)
                .execute(&self.db)
                .await?;
            purged += 1;
        }
        Ok(purged)
    }
}
