//! 구독 플랜 (ADR 0077): 무료 · PRO · PRO+. 이용 권한(`pro`) 하나에 플랜 id 로 등급을 나눈다.
//! - 그림: 기간마다 (`pro_credits`), 무료는 처음 한 번 (`BC_FREE_CREDITS`).
//! - 말: 소담과 하루(24시간)에 말한 횟수 — 그림을 그린 말도 센다. 한도는 원격 설정 `chat_daily_*`.
use sqlx::PgPool;
use uuid::Uuid;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Tier {
    Free,
    Pro,
    Plus,
}

impl Tier {
    pub fn name(self) -> &'static str {
        match self {
            Tier::Free => "free",
            Tier::Pro => "pro",
            Tier::Plus => "plus",
        }
    }

    /// 하루 말 한도 원격 설정 키.
    fn chat_key(self) -> &'static str {
        match self {
            Tier::Free => "chat_daily_free",
            Tier::Pro => "chat_daily_pro",
            Tier::Plus => "chat_daily_plus",
        }
    }

    /// 플랜 id (`entitlements.plan`, 상품 id) → 등급. 모르는 id 거나 비어 있으면 PRO (이용 권한은 있으니).
    pub fn of_plan(plan: Option<&str>) -> Tier {
        let tier = plan.and_then(|id| {
            crate::revenuecat::products()
                .values()
                .find(|p| p.id == id)
                .and_then(|p| p.tier.clone())
        });
        match tier.as_deref() {
            Some("plus") => Tier::Plus,
            _ => Tier::Pro,
        }
    }
}

/// 지금 등급. PRO 가 살아 있으면(유예 포함, 평생은 만료 없음) 플랜 id 로, 아니면 무료.
pub async fn tier(db: &PgPool, user: Uuid) -> Result<Tier, sqlx::Error> {
    let row: Option<Option<String>> = sqlx::query_scalar(
        "SELECT plan FROM entitlements WHERE user_id = $1 AND product = 'pro'
            AND status IN ('active', 'grace') AND (expires_at IS NULL OR expires_at > now())",
    )
    .bind(user)
    .fetch_optional(db)
    .await?;
    Ok(match row {
        None => Tier::Free,
        Some(plan) => Tier::of_plan(plan.as_deref()),
    })
}

/// 그 등급의 하루 말 한도 (운영자가 바꾼 값 → SSOT 기본값).
pub async fn chat_limit(db: &PgPool, tier: Tier) -> Result<i64, sqlx::Error> {
    crate::pro_credits::amount(db, tier.chat_key()).await
}

/// 최근 24시간 소담과 말한 횟수 (멈춘 것·실패한 것도 센다 — 이미 돈이 들었을 수 있다).
pub async fn chat_used(db: &PgPool, user: Uuid) -> Result<i64, sqlx::Error> {
    let agents: Vec<String> = crate::ai::templates::catalog()
        .templates
        .iter()
        .filter(|(_, t)| t.agent)
        .map(|(id, _)| id.clone())
        .collect();
    sqlx::query_scalar(
        "SELECT count(*) FROM ai_jobs WHERE user_id = $1 AND kind = $2
            AND payload->>'template' = ANY($3) AND created_at > now() - interval '24 hours'",
    )
    .bind(user)
    .bind(crate::ai::JOB_KIND)
    .bind(&agents)
    .fetch_one(db)
    .await
}
