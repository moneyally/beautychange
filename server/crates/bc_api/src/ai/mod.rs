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

pub mod agent;
pub mod cache;
pub mod context;
pub mod crypto;
pub mod http;
pub mod memory;
pub mod openai;
pub mod popular;
pub mod reports;
pub mod templates;
pub mod usage;
pub mod words;

use crate::{
    credits,
    error::ApiError,
    jobs::{Job, PgQueue, Queue},
    storage::{ImageKind, Storage},
};
use chrono::{Datelike, Utc};
use openai::{EditError, EditRequest, ImageEditor};
use serde_json::json;
use sqlx::PgPool;
use std::{sync::Arc, time::Duration};
use uuid::Uuid;

pub const JOB_KIND: &str = "ai.template";
/// 일꾼 임대 시간. 소담(생각 라운드 몇 번 + 그림 170초 + 마무리 답)이 끝날 때까지 다른 일꾼이 가져가지 않게.
pub const LEASE: Duration = Duration::from_secs(420);

/// 이미 만들기 시작한 뒤에 멈춰도 크레딧을 돌려주는 횟수 (한 사람, 24시간). 줄 서 있을 때 멈추면 세지 않고 늘 돌려준다.
/// 시작한 뒤엔 우리가 이미 이미지 요금을 내므로, 만들고 멈추기를 되풀이해 요금만 태우지 못하게 한다.
pub const LATE_CANCEL_REFUNDS: i64 = 3;

/// 멈춘 작업의 error 값. 뒤의 것은 크레딧을 돌려주지 않는다.
const CANCELED: &str = "canceled";
const CANCELED_SPENT: &str = "canceled_spent";

/// 답을 기다리다 끊긴 만들기를 몇 번까지 하나 (처음 포함). 끊긴 것도 요금은 나갔을 수 있다.
const TIMEOUT_TRIES: i32 = 2;

/// 만드는 동안 멈췄는지 보는 간격.
const STOP_POLL: Duration = Duration::from_secs(2);

/// 앱이 보낸 만들기 요청 (사진은 이미 바이트로 받음).
pub struct NewJob {
    pub template: String,
    pub variants: u32,
    pub prompt: Option<String>,
    pub consent_other: bool,
    /// 소담 카드(되묻기)에 답해서 보낸 말. 이 차례엔 다시 묻지 않는다.
    pub answer: bool,
    /// 사용자 폰에 있는 취향 기억 (줄마다 하나). 서버엔 작업과 같이 24시간만 남는다.
    pub memory: Vec<String>,
    /// 같은 대화의 앞 작업 id (최근 것까지 [context::MAX_TURNS]개). 내용은 서버가 그 사람 작업에서 꺼낸다.
    pub context: Vec<Uuid>,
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
    /// blocked (안전 정책 거절) | canceled (본인이 멈춤) | failed.
    pub error: Option<&'static str>,
    /// 끝나지 못했고 크레딧을 돌려받았는지.
    pub refunded: bool,
    pub expired: bool,
    /// 소담이 적은 '지금 하는 일' 한 줄들 (ADR 0075). 소담 대화가 아니거나 아직 생각 전이면 빈 목록.
    pub notes: Vec<String>,
    /// 소담의 생각 요약 (한국어로 옮긴 것). 흘러오는 동안 계속 바뀐다.
    pub thinking: Option<String>,
    /// 소담이 대화 칸에 쓴 답 (마크다운). 쓰는 중이면 쓰던 데까지. 보관 시간이 지나면 지운다.
    pub reply: Option<String>,
    /// 소담이 되묻는 카드 (질문 + 고를 것). 소담이 그 사용자·사진에 맞춰 쓴 글. 없으면 빈 목록.
    pub ask: Vec<agent::Ask>,
    /// 이번 말에서 뽑은 오래 기억할 본인 취향. 저장은 앱이 (폰에만).
    pub remember: Vec<memory::Remember>,
    /// 잊어 달라고 한 앞 기억 (앱이 보낸 글 그대로).
    pub forget: Vec<String>,
    /// 그림이 다 떨어져서 말로만 답한 작업 (ADR 0076). 앱이 묶음 카드를 띄운다.
    pub out_of_pictures: bool,
}

/// 소담이 생각·답을 작업에 적는 곳: 그 작업의 임대를 가진 일꾼만 (늦게 온 일꾼이 덮지 않게).
struct JobStore {
    db: PgPool,
    id: Uuid,
    lease: chrono::DateTime<Utc>,
}

impl agent::Store for JobStore {
    fn save(&self, turn: serde_json::Value) -> crate::storage::BoxFut<'_, ()> {
        Box::pin(async move {
            let r = sqlx::query(
                "UPDATE ai_jobs SET agent = $2 WHERE id = $1 AND status = 'running' AND lease_until = $3",
            )
            .bind(self.id)
            .bind(turn)
            .bind(self.lease)
            .execute(&self.db)
            .await;
            if let Err(e) = r {
                tracing::warn!(job = %self.id, error = ?e, "소담 생각을 적지 못함");
            }
        })
    }
}

pub struct AiService {
    pub db: PgPool,
    pub storage: Arc<dyn Storage>,
    pub editor: Arc<dyn ImageEditor>,
    /// 말로 효과 만들기 (ADR 0068).
    pub words: Arc<dyn words::TextModel>,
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
    Option<serde_json::Value>,
);

/// 서버 전체가 하루(24시간)에 받는 소담 대화 수. 안 그리면 크레딧을 돌려주므로 사람마다 횟수만으로는 요금이 안 막힌다.
pub const AGENT_SERVER_DAILY: i64 = 5000;

fn key_in(job: Uuid, i: usize, kind: ImageKind) -> String {
    format!("ai/{}/in_{i}.{}", job.simple(), kind.ext())
}

fn key_mask(job: Uuid) -> String {
    format!("ai/{}/mask.png", job.simple())
}

pub(crate) fn key_out(job: Uuid, i: u32) -> String {
    format!("ai/{}/out_{i}.png", job.simple())
}

fn prefix(job: Uuid) -> String {
    format!("ai/{}", job.simple())
}

/// 올해 15살이 되는 해부터 쓴다 (ADR 0044). 그 해면 생일 전이어도 만 14세라, 개인정보보호법의
/// '만 14세 미만 법정대리인 동의'(22조의2) 대상이 우리 서버에 들어오지 않는다. 앱도 처음 화면에서 막는다.
pub fn too_young(birth_year: Option<i32>, year: i32) -> bool {
    birth_year.is_some_and(|y| year - y < 15)
}

impl AiService {
    async fn old_enough(&self, user: Uuid) -> Result<(), ApiError> {
        let birth_year: Option<i32> =
            sqlx::query_scalar("SELECT birth_year FROM users WHERE id = $1")
                .bind(user)
                .fetch_one(&self.db)
                .await?;
        if too_young(birth_year, Utc::now().year()) {
            return Err(ApiError::Forbidden("minor_restricted"));
        }
        Ok(())
    }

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
            if templates::too_long(e, cat.prompt_max_chars) {
                return Err(ApiError::BadRequest("prompt_too_long"));
            }
        }
        // 소담은 사진 없이도(물어보기·새로 그리기) 받고 여러 장도 받는다. 두 장부터는 다른 사람 사진일 수 있어 동의를 묻는다.
        let (least, most) = if t.agent {
            (0, cat.agent.max_photos)
        } else {
            (t.inputs, t.inputs)
        };
        if req.images.len() < least {
            return Err(ApiError::BadRequest("missing_image"));
        }
        if req.images.len() > most {
            return Err(ApiError::BadRequest("too_many_images"));
        }
        let others = if t.agent {
            req.images.len() > 1
        } else {
            t.needs_other_consent()
        };
        if others && !req.consent_other {
            return Err(ApiError::BadRequest("consent_required"));
        }
        if t.agent && req.variants != 1 {
            return Err(ApiError::BadRequest("bad_variants"));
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

        self.old_enough(user).await?;

        if let Some(k) = &client_key
            && let Some(id) = self.find_by_client_key(user, k).await?
        {
            return Ok(id);
        }
        // 신고가 쌓여 멈춘 템플릿: 사진을 올리기 전이 아니라 돈을 빼기 전에 막는다 (앱 목록은 최대 10분 늦다).
        if reports::paused(&self.db).await?.contains(&req.template) {
            return Err(ApiError::Conflict("template_paused"));
        }
        let answers = if t.agent {
            self.agent_room(user, &req).await?
        } else {
            None
        };
        self.money_room(Some(user)).await?;

        let id = Uuid::now_v7();
        if let Err(e) = self.keep_inputs(id, &req, &kinds).await {
            let _ = self.storage.delete_prefix(&prefix(id)).await;
            return Err(e.into());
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
                t.agent,
                answers,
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

    /// 소담 하루 횟수 (ADR 0077): 한 사람 24시간 = 그 플랜의 말 한도, 서버 전체 [AGENT_SERVER_DAILY] 번 (멈춘 것도 센다).
    /// 소담이 되물은 카드에 답한 말은 그 물음 하나에 한 번만 세지 않는다 — 앱이 `answer` 라고만 해서는 안 되고,
    /// 서버가 그 사람의 앞 작업(`context`) 가운데 실제로 물었고 아직 답하지 않은 작업을 찾아야 한다. 찾으면 그 작업 id.
    /// 답한 말은 다시 묻지 않으므로(`can_ask`) 공짜 답은 센 말 하나에 많아야 하나다.
    async fn agent_room(&self, user: Uuid, req: &NewJob) -> Result<Option<Uuid>, ApiError> {
        let all: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM ai_jobs
             WHERE kind = $1 AND payload->>'template' = $2 AND created_at > now() - interval '24 hours'",
        )
        .bind(JOB_KIND)
        .bind(&req.template)
        .fetch_one(&self.db)
        .await?;
        if all >= AGENT_SERVER_DAILY {
            tracing::error!("소담: 오늘 서버 전체 횟수를 다 썼어요");
            return Err(ApiError::AiBusy);
        }
        if req.answer
            && let Some(asked) = crate::plans::open_ask(&self.db, user, &req.context).await?
        {
            return Ok(Some(asked));
        }
        let tier = crate::plans::tier(&self.db, user).await?;
        let limit = crate::plans::chat_limit(&self.db, tier).await?;
        if crate::plans::chat_used(&self.db, user).await? >= limit {
            return Err(ApiError::DailyLimit);
        }
        Ok(None)
    }

    /// 하루 달러 상한 (소담 llm._check_budget): 서버 전체 넘으면 잠깐 막고, 한 사람 넘으면 그날은 막는다.
    pub(crate) async fn money_room(&self, user: Option<Uuid>) -> Result<(), ApiError> {
        let c = usage::costs();
        let (all, mine) = usage::spent(&self.db, user).await?;
        if all >= c.daily_micro() {
            tracing::error!(spent = all, "AI: 오늘 서버 전체 달러 상한을 다 썼어요");
            return Err(ApiError::AiBusy);
        }
        if mine >= c.user_daily_micro() {
            return Err(ApiError::DailyLimit);
        }
        Ok(())
    }

    async fn keep_inputs(&self, id: Uuid, req: &NewJob, kinds: &[ImageKind]) -> anyhow::Result<()> {
        for (i, (img, kind)) in req.images.iter().zip(kinds).enumerate() {
            self.storage.put(&key_in(id, i, *kind), img).await?;
        }
        if let Some(m) = &req.mask {
            self.storage.put(&key_mask(id), m).await?;
        }
        Ok(())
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
        talk_only: bool,
        answers: Option<Uuid>,
    ) -> Result<Option<Uuid>, ApiError> {
        let cost = unit * i64::from(req.variants);
        let mut tx = self.db.begin().await?;
        // 사용자 줄을 맨 먼저 잠근다. 작업 INSERT 가 외래 키로 약한 잠금을 먼저 잡고 차감에서 강한 잠금으로
        // 올리면, 동시에 온 두 요청이 서로를 기다리는 교착이 생긴다 (시험이 잡은 실제 버그).
        sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
            .bind(user)
            .execute(&mut *tx)
            .await?;
        // 같은 물음에 동시에 두 번 답했으면 잠금 뒤에 다시 보고, 늦은 쪽은 세는 말로 둔다.
        let answers = match answers {
            Some(asked) if crate::plans::answered(&mut *tx, user, asked).await? => None,
            a => a,
        };
        let payload = json!({
            "template": req.template,
            "variants": req.variants,
            "prompt": extra,
            "inputs": kinds.iter().map(|k| k.ext()).collect::<Vec<_>>(),
            "mask": req.mask.is_some(),
            "answer": req.answer,
            "answers": answers,
            "context": req.context,
            "memory": req.memory,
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
        if !ok && talk_only {
            // 소담: 그림이 다 떨어져도 말로는 돕는다 (ADR 0076). 크레딧 0, 그리기 도구 꺼짐 → 앱이 묶음 카드를 띄운다.
            sqlx::query(
                "UPDATE ai_jobs SET credits = 0, payload = payload || '{\"no_draw\": true}'::jsonb WHERE id = $1",
            )
            .bind(id)
            .execute(&mut *tx)
            .await?;
        } else if !ok {
            tx.rollback().await?;
            return Ok(None);
        }
        tx.commit().await?;
        Ok(Some(id))
    }

    pub async fn view(&self, user: Uuid, id: Uuid) -> Result<JobView, ApiError> {
        let row: Option<ViewRow> = sqlx::query_as(
            "SELECT payload, status, credits, result_count, error,
                        (purged_at IS NOT NULL OR expires_at < now()), agent
                 FROM ai_jobs WHERE id = $1 AND user_id = $2 AND kind = $3",
        )
        .bind(id)
        .bind(user)
        .bind(JOB_KIND)
        .fetch_optional(&self.db)
        .await?;
        let (payload, status, credits, results, error, expired, agent) =
            row.ok_or(ApiError::NotFound)?;
        let done = status == "done";
        let turn = agent.and_then(|a| serde_json::from_value::<agent::Turn>(a).ok());
        // 소담이 그리지 않고 말로만 답했다 → 돌려받았다.
        let unused = done && results == Some(0);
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
                ("failed", Some(CANCELED | CANCELED_SPENT)) => Some("canceled"),
                ("failed", _) => Some("failed"),
                _ => None,
            },
            refunded: (status == "failed" && error.as_deref() != Some(CANCELED_SPENT)) || unused,
            notes: turn.as_ref().map(|t| t.notes.clone()).unwrap_or_default(),
            thinking: turn
                .as_ref()
                .map(|t| t.thinking.clone())
                .filter(|r| !r.is_empty() && !expired),
            ask: turn
                .as_ref()
                .filter(|_| !expired)
                .map(|t| t.ask.clone())
                .unwrap_or_default(),
            remember: turn
                .as_ref()
                .filter(|_| !expired)
                .map(|t| t.remember.clone())
                .unwrap_or_default(),
            forget: turn
                .as_ref()
                .filter(|_| !expired)
                .map(|t| t.forget.clone())
                .unwrap_or_default(),
            reply: turn.map(|t| t.reply).filter(|r| !r.is_empty() && !expired),
            out_of_pictures: payload["no_draw"].as_bool().unwrap_or(false),
            expired,
            status,
        })
    }

    /// 본인이 멈추기. 이미 끝난 작업이면 아무것도 안 바꾸고 그 상태를 돌려준다 (다 된 결과는 그대로 볼 수 있다).
    /// 넣은 사진은 다음 정리 때 지운다 (보관 시간을 지금으로 당김).
    pub async fn cancel(&self, user: Uuid, id: Uuid) -> Result<JobView, ApiError> {
        let mut tx = self.db.begin().await?;
        // 같은 사람의 멈추기 둘이 동시에 와도 횟수를 같이 세지 않게 사용자 줄부터 잠근다.
        sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
            .bind(user)
            .execute(&mut *tx)
            .await?;
        let status: Option<String> = sqlx::query_scalar(
            "SELECT status FROM ai_jobs WHERE id = $1 AND user_id = $2 AND kind = $3 FOR UPDATE",
        )
        .bind(id)
        .bind(user)
        .bind(JOB_KIND)
        .fetch_optional(&mut *tx)
        .await?;
        let started = match status.as_deref() {
            None => return Err(ApiError::NotFound),
            Some("queued") => false,
            Some("running") => true,
            Some(_) => {
                tx.rollback().await?;
                return self.view(user, id).await;
            }
        };
        let late: i64 = sqlx::query_scalar(
            "SELECT count(*) FROM ai_jobs WHERE user_id = $1 AND kind = $2 AND error = $3
               AND attempts > 0 AND updated_at > now() - interval '24 hours'",
        )
        .bind(user)
        .bind(JOB_KIND)
        .bind(CANCELED)
        .fetch_one(&mut *tx)
        .await?;
        let refund = !started || late < LATE_CANCEL_REFUNDS;
        sqlx::query(
            "UPDATE ai_jobs SET status = 'failed', error = $2, lease_until = NULL,
                    expires_at = now(), updated_at = now() WHERE id = $1",
        )
        .bind(id)
        .bind(if refund { CANCELED } else { CANCELED_SPENT })
        .execute(&mut *tx)
        .await?;
        tx.commit().await?;
        self.refund_if_failed(id).await?;
        self.view(user, id).await
    }

    /// 만드는 동안 본인이 멈췄는지 가끔 본다 → 멈췄으면 바깥 요청을 그 자리에서 끊는다.
    async fn stopped(&self, id: Uuid) {
        loop {
            tokio::time::sleep(STOP_POLL).await;
            let status: Result<Option<String>, _> =
                sqlx::query_scalar("SELECT status FROM ai_jobs WHERE id = $1")
                    .bind(id)
                    .fetch_optional(&self.db)
                    .await;
            if matches!(status, Ok(Some(s)) if s == "failed") {
                return;
            }
        }
    }

    /// 멈춘 작업에 늦게 온 결과를 남기지 않는다 (다른 일꾼이 다시 잡은 작업은 건드리지 않는다).
    async fn drop_if_stopped(&self, id: Uuid) -> anyhow::Result<()> {
        let failed: bool = sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM ai_jobs WHERE id = $1 AND status = 'failed')",
        )
        .bind(id)
        .fetch_one(&self.db)
        .await?;
        if failed {
            self.storage.delete_prefix(&prefix(id)).await?;
        }
        Ok(())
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
        // 줄 서 있는 동안 서버 하루 상한을 넘었으면 만들지 않고 돌려준다 (소담: 부르기 전마다 예산 확인).
        if let Err(ApiError::AiBusy) = self.money_room(None).await {
            self.give_up(&job, "budget").await?;
            return Ok(true);
        }
        let meter = Arc::new(usage::Meter::default());
        let made = tokio::select! {
            made = usage::metered(meter.clone(), self.run(&job)) => made,
            () = self.stopped(job.id) => {
                self.save_usage(&meter, job.id).await;
                self.drop_if_stopped(job.id).await?;
                return Ok(true);
            }
        };
        self.save_usage(&meter, job.id).await;
        match made {
            Ok(images) => {
                if let Err(e) = self.keep_outputs(job.id, &images).await {
                    // 저장할 자리가 없다. 다시 만들면 이미지 요금만 또 나가므로 여기서 끝내고 돌려준다.
                    tracing::error!(job = %job.id, error = ?e, "결과를 저장하지 못함");
                    self.give_up(&job, "storage").await?;
                    return Ok(true);
                }
                sqlx::query(
                    "UPDATE ai_jobs SET result_count = $2 WHERE id = $1 AND lease_until = $3",
                )
                .bind(job.id)
                .bind(images.len() as i32)
                .bind(job.lease_until)
                .execute(&self.db)
                .await?;
                if !q.complete(&job, Some(&prefix(job.id))).await? {
                    self.drop_if_stopped(job.id).await?;
                } else if images.is_empty() {
                    // 소담이 말로만 답했다: 그림 요금이 안 나갔으니 크레딧을 돌려준다.
                    self.refund_if_failed(job.id).await?;
                }
            }
            Err(e @ (EditError::Transient(_) | EditError::Timeout))
                if e != EditError::Timeout || job.attempts < TIMEOUT_TRIES =>
            {
                let wait = Duration::from_secs(15 * u64::from(job.attempts.max(1) as u32));
                q.fail(&job, &e.to_string(), wait).await?;
                self.refund_if_failed(job.id).await?;
            }
            Err(EditError::Blocked) => self.give_up(&job, "blocked").await?,
            Err(e) => self.give_up(&job, &e.to_string()).await?,
        }
        Ok(true)
    }

    /// 요금 기록. 못 적어도 작업 결과는 그대로 (기록 실패로 사용자가 잃는 것이 없게).
    async fn save_usage(&self, meter: &usage::Meter, job: Uuid) {
        if let Err(e) = meter.save(&self.db, Some(job)).await {
            tracing::error!(job = %job, error = ?e, "AI 요금을 적지 못함");
        }
    }

    async fn keep_outputs(&self, id: Uuid, images: &[Vec<u8>]) -> anyhow::Result<()> {
        for (i, img) in images.iter().enumerate() {
            let key = key_out(id, i as u32);
            if self.storage.put(&key, img).await.is_err() {
                self.storage.put(&key, img).await?;
            }
        }
        Ok(())
    }

    /// 다시 하지 않고 실패로 끝낸 뒤 크레딧을 돌려준다.
    async fn give_up(&self, job: &Job, error: &str) -> Result<(), sqlx::Error> {
        sqlx::query(
            "UPDATE ai_jobs SET status = 'failed', error = left($2, 500), lease_until = NULL,
                    updated_at = now()
             WHERE id = $1 AND status = 'running' AND lease_until = $3",
        )
        .bind(job.id)
        .bind(error)
        .bind(job.lease_until)
        .execute(&self.db)
        .await?;
        self.refund_if_failed(job.id).await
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
        if t.agent {
            return self.run_agent(job, &images).await;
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
        usage::purpose(
            "template",
            self.editor.edit(EditRequest {
                model: cat.model.clone(),
                prompt: templates::final_prompt(t, p["prompt"].as_str()),
                size: templates::output_size(t, first),
                quality: cat.quality.clone(),
                n: p["variants"].as_u64().unwrap_or(1) as u32,
                images,
                mask,
            }),
        )
        .await
    }

    /// 소담 한 마디 (ADR 0075): 생각 → 적어 두기 → 그리기(정했으면). 다시 하는 작업이면 적어 둔 생각을 다시 쓴다
    /// (생각 요금을 두 번 내지 않게, 앱에 보인 한 줄·답이 바뀌지 않게).
    async fn run_agent(
        &self,
        job: &Job,
        images: &[(Vec<u8>, &'static str)],
    ) -> Result<Vec<Vec<u8>>, EditError> {
        let cat = templates::catalog();
        let words = job.payload["prompt"].as_str().unwrap_or_default();
        let (kept, owner): (Option<serde_json::Value>, Option<Uuid>) =
            sqlx::query_as("SELECT agent, user_id FROM ai_jobs WHERE id = $1")
                .bind(job.id)
                .fetch_one(&self.db)
                .await
                .map_err(|e| EditError::Transient(e.to_string()))?;
        let store = JobStore {
            db: self.db.clone(),
            id: job.id,
            lease: job.lease_until,
        };
        let first = images.first().and_then(|(b, _)| templates::png_size(b));
        let ids: Vec<Uuid> = job.payload["context"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str()?.parse().ok())
            .collect();
        // 지운 계정의 작업은 앞 대화가 없다 (주인이 없으면 남의 작업을 꺼낼 수 없게 빈 것으로).
        let past = match owner {
            Some(user) => context::load(&self.db, user, job.id, &ids)
                .await
                .map_err(|e| EditError::Transient(e.to_string()))?,
            None => context::Context::default(),
        };
        let said = format!("{}\n{words}", past.said);
        let memory: Vec<String> = job.payload["memory"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| v.as_str().map(str::to_string))
            .collect();
        agent::run(&agent::Ctx {
            brain: self.words.as_ref(),
            painter: self.editor.as_ref(),
            store: &store,
            model: &cat.agent.model,
            helper: &cat.agent.helper,
            image_model: &cat.model,
            quality: &cat.quality,
            rules: &cat.agent.rules,
            words,
            said: &said,
            history: &past.history,
            memory: &memory,
            photos: images,
            size: templates::match_size(first),
            kept: kept.and_then(|v| serde_json::from_value(v).ok()),
            can_ask: !job.payload["answer"].as_bool().unwrap_or(false),
            no_draw: job.payload["no_draw"].as_bool().unwrap_or(false),
        })
        .await
    }

    /// 실패로 끝났거나 그림 없이 끝났으면(소담이 말로만 답함) 크레딧을 돌려준다. 몇 번 불러도 한 번만.
    pub async fn refund_if_failed(&self, id: Uuid) -> Result<(), sqlx::Error> {
        let row: Option<(Uuid, i64)> = sqlx::query_as(
            "SELECT j.user_id, j.credits FROM ai_jobs j JOIN users u ON u.id = j.user_id
             WHERE j.id = $1 AND (j.status = 'failed' OR (j.status = 'done' AND j.result_count = 0))
               AND j.credits > 0 AND u.deleted_at IS NULL
               AND j.error IS DISTINCT FROM 'canceled_spent'",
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
             WHERE j.kind = $1 AND (j.status = 'failed' OR (j.status = 'done' AND j.result_count = 0))
               AND j.credits > 0 AND j.user_id IS NOT NULL
               AND j.error IS DISTINCT FROM 'canceled_spent'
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
        purge(&self.db, self.storage.as_ref(), self.retention_hours).await
    }
}

/// 보관 시간이 지난 사진·결과·적은 말을 지운다. AI 를 끈 서버에서도 돌린다 (끄기 전에 받은 사진도 24시간 약속).
/// 하나를 못 지워도 나머지는 계속 지우고, 못 지운 것은 다음에 다시 한다.
pub async fn purge(
    db: &PgPool,
    storage: &dyn Storage,
    retention_hours: i32,
) -> anyhow::Result<u64> {
    let expired: Vec<Uuid> = sqlx::query_scalar(
        "SELECT id FROM ai_jobs WHERE kind = $1 AND purged_at IS NULL AND expires_at < now()
         ORDER BY expires_at LIMIT 500",
    )
    .bind(JOB_KIND)
    .fetch_all(db)
    .await?;
    let mut purged = 0;
    for id in expired {
        if let Err(e) = storage.delete_prefix(&prefix(id)).await {
            tracing::error!(job = %id, error = ?e, "AI 사진을 지우지 못함");
            continue;
        }
        sqlx::query(
            "UPDATE ai_jobs SET purged_at = now(), input_key = NULL, output_key = NULL,
                    payload = payload - 'prompt', agent = NULL WHERE id = $1",
        )
        .bind(id)
        .execute(db)
        .await?;
        purged += 1;
    }
    // 주인 없는 폴더: 올리다 끊겼거나, 지운 뒤에 늦게 써졌거나. 이름(uuidv7)에 만든 때가 들어 있다.
    let old = Utc::now().timestamp() - (i64::from(retention_hours) + 1) * 3600;
    let mut stray: Vec<Uuid> = storage
        .list("ai")
        .await?
        .iter()
        .filter_map(|n| Uuid::parse_str(n).ok())
        .filter(|id| {
            id.get_timestamp()
                .is_some_and(|t| (t.to_unix().0 as i64) < old)
        })
        .collect();
    let kept: Vec<Uuid> =
        sqlx::query_scalar("SELECT id FROM ai_jobs WHERE id = ANY($1) AND purged_at IS NULL")
            .bind(&stray)
            .fetch_all(db)
            .await?;
    stray.retain(|id| !kept.contains(id));
    for id in stray {
        match storage.delete_prefix(&prefix(id)).await {
            Ok(()) => {
                tracing::warn!(job = %id, "주인 없는 AI 사진 폴더를 지움");
                purged += 1;
            }
            Err(e) => tracing::error!(job = %id, error = ?e, "AI 사진을 지우지 못함"),
        }
    }
    Ok(purged)
}
