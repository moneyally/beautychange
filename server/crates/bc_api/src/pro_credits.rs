//! PRO 기간 크레딧 (ADR 0030, 정책 ADR 0029 7).
//!
//! - 주간 구독은 7일마다 `credits_weekly`, 월간·연간은 한 달마다 `credits_monthly`·`credits_yearly_per_month`.
//!   수는 원격 설정(운영자가 바꾼 값, 없으면 SSOT 기본값). 평생(일회 구매)은 기간 크레딧이 없다 (원가가 끝없이 생긴다).
//! - 연간 구독은 RevenueCat 이 매달 알려 주지 않는다 → 웹훅이 아니라 이 정리 작업이 PRO 상태(`entitlements`)를 보고 준다.
//! - 이월 없음: 기간이 끝나면 그 기간에 준 것 중 안 쓴 만큼만 거둔다. AI 에 쓴 크레딧(+돌려받은 것)을 그 기간 몫에서 먼저
//!   뺀 것으로 본다. 산 크레딧은 건드리지 않고, 잔액보다 많이 거두지 않는다 (잔액이 0 아래로 가지 않게).
//! - 새 기간은 PRO 가 `active` 이고 만료 시각이 지나지 않았을 때만 연다 (결제 문제 유예 중엔 새로 주지 않음).
//!   환불(`refunded`)되면 열린 기간을 바로 닫아 남은 몫을 거둔다.
//! - 지급·소멸 모두 원장 `idem_key` 로 한 번만, 사용자 줄을 잠근 트랜잭션 안에서 (AI 차감과 겹치지 않게).

use crate::remote_config;
use chrono::{DateTime, Utc};
use sqlx::{PgConnection, PgPool};
use uuid::Uuid;

/// 이 기간에 AI 로 쓴·돌려받은 크레딧의 원장 이유 (ai/mod.rs).
pub const AI_REASONS: &[&str] = &["ai_template", "ai_refund"];

/// 앞 기간이 이만큼 안에 끝났으면 이어서(끝 시각부터) 새 기간을 연다. 더 오래 비었으면(구독이 끊겼다 다시) 지금부터.
pub const CONTINUE_WITHIN_HOURS: i64 = 24;

/// 기간 크레딧 상한 (운영자 실수로 큰 값을 넣어도).
pub const MAX_PER_PERIOD: i64 = 1000;

/// 상품 → (기간 길이 SQL interval, 원격 설정 키). 기간 크레딧이 없는 상품은 None.
pub fn plan_spec(plan: &str) -> Option<(&'static str, &'static str)> {
    match plan {
        "pro_weekly" => Some(("7 days", "credits_weekly")),
        "pro_monthly" => Some(("1 month", "credits_monthly")),
        "pro_yearly" => Some(("1 month", "credits_yearly_per_month")),
        "pro_plus_monthly" | "pro_plus_yearly" => Some(("1 month", "credits_plus_monthly")),
        _ => None,
    }
}

/// 원격 설정 값 (운영자가 바꾼 값 → 없으면 SSOT 기본값), 0..=MAX_PER_PERIOD.
pub async fn amount(db: &PgPool, key: &str) -> Result<i64, sqlx::Error> {
    let set: Option<serde_json::Value> =
        sqlx::query_scalar("SELECT value FROM remote_config WHERE key = $1")
            .bind(key)
            .fetch_optional(db)
            .await?;
    let v = set
        .and_then(|v| v.as_i64())
        .or_else(|| {
            remote_config::keys()
                .iter()
                .find(|k| k.key == key)
                .and_then(|k| k.default.as_i64())
        })
        .unwrap_or(0);
    Ok(v.clamp(0, MAX_PER_PERIOD))
}

/// 정리 한 번: 끝난(또는 환불·삭제된) 기간을 닫고, PRO 인데 열린 기간이 없는 사람에게 새 기간을 연다.
/// 돌려주는 값 = (닫은 기간 수, 연 기간 수).
pub async fn sweep(db: &PgPool) -> Result<(u64, u64), sqlx::Error> {
    let due: Vec<(Uuid, DateTime<Utc>)> = sqlx::query_as(
        "SELECT p.user_id, p.period_start FROM pro_credit_periods p
           JOIN users u ON u.id = p.user_id
          WHERE NOT p.closed
            AND (p.period_end <= now()
                 OR u.deleted_at IS NOT NULL
                 OR EXISTS (SELECT 1 FROM entitlements e
                             WHERE e.user_id = p.user_id AND e.product = 'pro' AND e.status = 'refunded'))",
    )
    .fetch_all(db)
    .await?;
    let mut closed = 0;
    for (user, start) in due {
        let mut tx = db.begin().await?;
        lock_user(&mut tx, user).await?;
        if close_period(&mut tx, user, start).await? {
            closed += 1;
        }
        tx.commit().await?;
    }

    let want: Vec<(Uuid, String)> = sqlx::query_as(
        "SELECT e.user_id, e.plan FROM entitlements e
           JOIN users u ON u.id = e.user_id
          WHERE e.product = 'pro' AND e.status = 'active'
            AND (e.expires_at IS NULL OR e.expires_at > now())
            AND e.plan IS NOT NULL AND u.deleted_at IS NULL
            AND NOT EXISTS (SELECT 1 FROM pro_credit_periods p WHERE p.user_id = e.user_id AND NOT p.closed)",
    )
    .fetch_all(db)
    .await?;
    let mut opened = 0;
    for (user, plan) in want {
        let Some((len, key)) = plan_spec(&plan) else {
            continue;
        };
        let granted = amount(db, key).await?;
        let mut tx = db.begin().await?;
        lock_user(&mut tx, user).await?;
        if open_period(&mut tx, user, &plan, len, granted).await? {
            opened += 1;
        }
        tx.commit().await?;
    }
    Ok((closed, opened))
}

async fn lock_user(tx: &mut PgConnection, user: Uuid) -> Result<(), sqlx::Error> {
    sqlx::query("SELECT id FROM users WHERE id = $1 FOR UPDATE")
        .bind(user)
        .execute(&mut *tx)
        .await?;
    Ok(())
}

fn key(user: Uuid, start: DateTime<Utc>) -> String {
    format!("pro:{user}:{}", start.timestamp_millis())
}

/// 새 기간을 열고 크레딧을 넣는다 (사용자 줄을 잠근 뒤 불러야 한다). 이미 열린 기간이 있으면 아무것도 안 한다.
async fn open_period(
    tx: &mut PgConnection,
    user: Uuid,
    plan: &str,
    len: &str,
    granted: i64,
) -> Result<bool, sqlx::Error> {
    let start: Option<DateTime<Utc>> = sqlx::query_scalar(
        "INSERT INTO pro_credit_periods (user_id, period_start, period_end, plan, granted)
         SELECT $1, s, s + $3::interval, $2, $4
           FROM (SELECT CASE WHEN last_end IS NOT NULL
                                  AND last_end > now() - make_interval(hours => $5)
                                  AND last_end <= now()
                             THEN last_end ELSE now() END AS s
                   FROM (SELECT max(period_end) AS last_end FROM pro_credit_periods WHERE user_id = $1) m) x
          WHERE NOT EXISTS (SELECT 1 FROM pro_credit_periods WHERE user_id = $1 AND NOT closed)
         ON CONFLICT DO NOTHING
         RETURNING period_start",
    )
    .bind(user)
    .bind(plan)
    .bind(len)
    .bind(granted)
    .bind(CONTINUE_WITHIN_HOURS as i32)
    .fetch_optional(&mut *tx)
    .await?;
    let Some(start) = start else {
        return Ok(false);
    };
    if granted > 0 {
        sqlx::query(
            "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
             VALUES ($1, $2, 'pro_period', $3) ON CONFLICT (idem_key) DO NOTHING",
        )
        .bind(user)
        .bind(granted)
        .bind(key(user, start))
        .execute(&mut *tx)
        .await?;
    }
    Ok(true)
}

/// 기간을 닫고 안 쓴 몫을 거둔다 (사용자 줄을 잠근 뒤). 이미 닫혔으면 false.
/// 안 쓴 몫 = 준 것 − 이 기간 AI 순사용(쓴 것 − 돌려받은 것), 0 ~ 준 것 사이, 그리고 지금 잔액 이하.
pub async fn close_period(
    tx: &mut PgConnection,
    user: Uuid,
    start: DateTime<Utc>,
) -> Result<bool, sqlx::Error> {
    let row: Option<(i64, DateTime<Utc>)> = sqlx::query_as(
        "UPDATE pro_credit_periods SET closed = true
          WHERE user_id = $1 AND period_start = $2 AND NOT closed
         RETURNING granted, period_end",
    )
    .bind(user)
    .bind(start)
    .fetch_optional(&mut *tx)
    .await?;
    let Some((granted, end)) = row else {
        return Ok(false);
    };
    let reasons: Vec<String> = AI_REASONS.iter().map(|r| (*r).to_owned()).collect();
    // 일찍 닫으면(환불·삭제·합치기) 지금까지의 사용만 본다.
    let (net_ai, balance): (i64, i64) = sqlx::query_as(
        "SELECT COALESCE(SUM(delta) FILTER (WHERE reason = ANY($2) AND created_at >= $3 AND created_at < LEAST($4, now())), 0)::bigint,
                COALESCE(SUM(delta), 0)::bigint
           FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .bind(&reasons)
    .bind(start)
    .bind(end)
    .fetch_one(&mut *tx)
    .await?;
    let unused = (granted + net_ai).clamp(0, granted).min(balance.max(0));
    if unused > 0 {
        sqlx::query(
            "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
             VALUES ($1, $2, 'pro_period_end', $3) ON CONFLICT (idem_key) DO NOTHING",
        )
        .bind(user)
        .bind(-unused)
        .bind(format!("{}:end", key(user, start)))
        .execute(&mut *tx)
        .await?;
    }
    Ok(true)
}

/// 익명 사용자가 계정에 붙을 때 (크레딧을 옮기기 전에 부른다): 계정에 열린 기간이 없으면 익명 쪽 기간을 옮기고
/// (같은 기간에 두 번 받지 않게), 있으면 익명 쪽 기간을 지금 닫아 안 쓴 몫을 거둔다.
/// 옮길 때는 익명 쪽에서 이미 AI 에 쓴 만큼 '준 것'을 줄여 둔다 — 그 사용은 계정 원장에 없어서, 안 줄이면
/// 기간 끝에 산 크레딧까지 거두게 된다.
pub async fn on_merge(tx: &mut PgConnection, from: Uuid, to: Uuid) -> Result<(), sqlx::Error> {
    let reasons: Vec<String> = AI_REASONS.iter().map(|r| (*r).to_owned()).collect();
    let moved = sqlx::query(
        "UPDATE pro_credit_periods p SET user_id = $2,
                granted = LEAST(p.granted, GREATEST(0, p.granted + COALESCE((
                    SELECT SUM(l.delta) FROM credit_ledger l
                     WHERE l.user_id = $1 AND l.reason = ANY($3) AND l.created_at >= p.period_start), 0)))
          WHERE p.user_id = $1 AND NOT p.closed
            AND NOT EXISTS (SELECT 1 FROM pro_credit_periods t WHERE t.user_id = $2 AND NOT t.closed)
            AND NOT EXISTS (SELECT 1 FROM pro_credit_periods t WHERE t.user_id = $2 AND t.period_start = p.period_start)",
    )
    .bind(from)
    .bind(to)
    .bind(&reasons)
    .execute(&mut *tx)
    .await?;
    if moved.rows_affected() > 0 {
        return Ok(());
    }
    close_open(tx, from).await
}

/// 열린 기간이 있으면 지금 닫는다.
pub async fn close_open(tx: &mut PgConnection, user: Uuid) -> Result<(), sqlx::Error> {
    lock_user(tx, user).await?;
    let open: Vec<DateTime<Utc>> = sqlx::query_scalar(
        "SELECT period_start FROM pro_credit_periods WHERE user_id = $1 AND NOT closed",
    )
    .bind(user)
    .fetch_all(&mut *tx)
    .await?;
    for start in open {
        close_period(tx, user, start).await?;
    }
    Ok(())
}

/// 앱 알약·내역 판에 보여 줄 나눔 (설계 docs/design/AI_CREDITS_FLOW.md, ADR 0076).
/// 잔액은 원장 합 하나 그대로이고(ADR 0009), 여기선 '이번 기간 몫 중 남은 것'만 계산한다 — 기간 끝에 거두는 계산과 같은 식.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize)]
pub struct Detail {
    /// 이번 기간 몫 중 남은 것 (기간이 없으면 0).
    pub period_left: i64,
    /// 이번 기간에 준 것 (기간이 없으면 0).
    pub period_total: i64,
    /// 다시 채워지는 때 (= 이번 기간 끝). 기간이 없으면 None.
    pub period_ends_at: Option<DateTime<Utc>>,
    /// 기간과 상관없이 쓸 때까지 남는 것 (묶음·처음 받은 것).
    pub bought: i64,
}

pub async fn detail(db: &PgPool, user: Uuid) -> Result<Detail, sqlx::Error> {
    let open: Option<(DateTime<Utc>, DateTime<Utc>, i64)> = sqlx::query_as(
        "SELECT period_start, period_end, granted FROM pro_credit_periods
          WHERE user_id = $1 AND NOT closed AND period_end > now()",
    )
    .bind(user)
    .fetch_optional(db)
    .await?;
    let reasons: Vec<String> = AI_REASONS.iter().map(|r| (*r).to_owned()).collect();
    let since = open.map(|o| o.0);
    let (net_ai, balance): (i64, i64) = sqlx::query_as(
        "SELECT COALESCE(SUM(delta) FILTER (WHERE reason = ANY($2) AND created_at >= $3), 0)::bigint,
                COALESCE(SUM(delta), 0)::bigint
           FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .bind(&reasons)
    .bind(since.unwrap_or_else(Utc::now))
    .fetch_one(db)
    .await?;
    let balance = balance.max(0);
    let Some((_, end, granted)) = open else {
        return Ok(Detail {
            period_left: 0,
            period_total: 0,
            period_ends_at: None,
            bought: balance,
        });
    };
    let left = (granted + net_ai).clamp(0, granted).min(balance);
    Ok(Detail {
        period_left: left,
        period_total: granted,
        period_ends_at: Some(end),
        bought: balance - left,
    })
}
