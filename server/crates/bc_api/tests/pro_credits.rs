//! PRO 기간 크레딧 (ADR 0030): 기간마다 지급, 이월 없음(안 쓴 것만 거둠), 환불·합치기·운영자 값.
mod common;

use bc_api::{credits, pro_credits};
use sqlx::PgPool;
use uuid::Uuid;

async fn user(db: &PgPool) -> Uuid {
    sqlx::query_scalar("INSERT INTO users DEFAULT VALUES RETURNING id")
        .fetch_one(db)
        .await
        .unwrap()
}

/// PRO 상태 넣기 (웹훅이 넣는 모양 그대로).
async fn subscribe(db: &PgPool, u: Uuid, plan: &str, status: &str) {
    sqlx::query(
        "INSERT INTO entitlements (user_id, product, status, expires_at, plan, event_at)
         VALUES ($1, 'pro', $2, now() + interval '300 days', $3, now())
         ON CONFLICT (user_id, product) DO UPDATE SET status = EXCLUDED.status, plan = EXCLUDED.plan",
    )
    .bind(u)
    .bind(status)
    .bind(plan)
    .execute(db)
    .await
    .unwrap();
}

async fn ledger(db: &PgPool, u: Uuid, delta: i64, reason: &str, key: &str) {
    sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, idem_key, created_at)
         VALUES ($1, $2, $3, $4, now() - interval '5 days')",
    )
    .bind(u)
    .bind(delta)
    .bind(reason)
    .bind(key)
    .execute(db)
    .await
    .unwrap();
}

/// 열린 기간을 '이미 끝난 기간'으로 옮긴다 (35일 전 시작 ~ 1시간 전 끝). 지급 줄도 그 시작으로.
async fn end_period(db: &PgPool, u: Uuid) {
    sqlx::query(
        "UPDATE pro_credit_periods SET period_start = now() - interval '35 days',
                period_end = now() - interval '1 hour' WHERE user_id = $1 AND NOT closed",
    )
    .bind(u)
    .execute(db)
    .await
    .unwrap();
}

async fn periods(db: &PgPool, u: Uuid) -> Vec<(i64, bool)> {
    sqlx::query_as(
        "SELECT granted, closed FROM pro_credit_periods WHERE user_id = $1 ORDER BY period_start",
    )
    .bind(u)
    .fetch_all(db)
    .await
    .unwrap()
}

async fn bal(db: &PgPool, u: Uuid) -> i64 {
    credits::balance(db, u).await.unwrap()
}

#[tokio::test]
async fn 월간_구독은_한_달_몫_25장을_한_번만_받는다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, u).await, 25);
    assert_eq!(periods(&db, u).await, vec![(25, false)]);
    let len: f64 = sqlx::query_scalar(
        "SELECT EXTRACT(EPOCH FROM period_end - period_start)::float8 / 86400 FROM pro_credit_periods WHERE user_id = $1",
    )
    .bind(u)
    .fetch_one(&db)
    .await
    .unwrap();
    assert!((28.0..=31.0).contains(&len), "한 달 기간이어야 함: {len}일");
}

#[tokio::test]
async fn 주간은_7일마다_6장_연간도_매달_25장_평생은_기간_크레딧_없음() {
    let db = common::fresh_db().await;
    let (w, y, l) = (user(&db).await, user(&db).await, user(&db).await);
    subscribe(&db, w, "pro_weekly", "active").await;
    subscribe(&db, y, "pro_yearly", "active").await;
    subscribe(&db, l, "pro_lifetime", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(
        (bal(&db, w).await, bal(&db, y).await, bal(&db, l).await),
        (6, 25, 0)
    );
    let days: f64 = sqlx::query_scalar(
        "SELECT EXTRACT(EPOCH FROM period_end - period_start)::float8 / 86400 FROM pro_credit_periods WHERE user_id = $1",
    )
    .bind(w)
    .fetch_one(&db)
    .await
    .unwrap();
    assert!((days - 7.0).abs() < 1e-6);
    assert!(periods(&db, l).await.is_empty());
}

#[tokio::test]
async fn 기간이_끝나면_안_쓴_몫만_거두고_산_크레딧은_그대로_다음_기간은_이어서() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    end_period(&db, u).await;
    ledger(&db, u, 50, "purchase", "buy-1").await;
    ledger(&db, u, -4, "ai_template", "job-1").await; // 이 기간에 AI 로 4개 씀
    assert_eq!(bal(&db, u).await, 71);

    let old_end: chrono::DateTime<chrono::Utc> =
        sqlx::query_scalar("SELECT period_end FROM pro_credit_periods WHERE user_id = $1")
            .bind(u)
            .fetch_one(&db)
            .await
            .unwrap();
    pro_credits::sweep(&db).await.unwrap();
    // 안 쓴 21장만 거둠 → 50, 새 기간 25 → 75
    assert_eq!(bal(&db, u).await, 75);
    assert_eq!(periods(&db, u).await, vec![(25, true), (25, false)]);
    let new_start: chrono::DateTime<chrono::Utc> = sqlx::query_scalar(
        "SELECT period_start FROM pro_credit_periods WHERE user_id = $1 AND NOT closed",
    )
    .bind(u)
    .fetch_one(&db)
    .await
    .unwrap();
    assert_eq!(new_start, old_end, "끊김 없이 이어서");
    // 다시 돌려도 더 거두거나 주지 않는다
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, u).await, 75);
}

#[tokio::test]
async fn 기간_몫보다_많이_썼으면_거둘_것이_없고_돌려받은_것은_다시_몫으로_친다() {
    let db = common::fresh_db().await;
    let (a, b) = (user(&db).await, user(&db).await);
    for u in [a, b] {
        subscribe(&db, u, "pro_monthly", "active").await;
    }
    pro_credits::sweep(&db).await.unwrap();
    for u in [a, b] {
        end_period(&db, u).await;
        ledger(&db, u, 20, "purchase", &format!("buy-{u}")).await;
    }
    ledger(&db, a, -30, "ai_template", "a-job").await; // 25 넘게 씀 (산 것까지)
    ledger(&db, b, -6, "ai_template", "b-job").await;
    ledger(&db, b, 6, "ai_refund", "b-refund").await; // 실패해서 돌려받음 → 안 쓴 셈
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, a).await, 15 + 25, "거둔 것 0, 새 기간 25");
    assert_eq!(bal(&db, b).await, 20 + 25, "안 쓴 25 거둠, 새 기간 25");
}

#[tokio::test]
async fn 잔액보다_많이_거두지_않는다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    end_period(&db, u).await;
    ledger(&db, u, -23, "refund", "store-refund").await; // 산 크레딧 환불로 잔액이 2
    subscribe(&db, u, "pro_monthly", "expired").await;
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, u).await, 0);
}

#[tokio::test]
async fn 환불되면_열린_기간을_바로_닫고_새로_주지_않는다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    subscribe(&db, u, "pro_monthly", "refunded").await;
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, u).await, 0);
    assert_eq!(periods(&db, u).await, vec![(25, true)]);
}

#[tokio::test]
async fn 결제_유예_중이거나_만료면_새_기간을_열지_않는다() {
    let db = common::fresh_db().await;
    let (g, x) = (user(&db).await, user(&db).await);
    subscribe(&db, g, "pro_monthly", "grace").await;
    subscribe(&db, x, "pro_monthly", "expired").await;
    pro_credits::sweep(&db).await.unwrap();
    assert!(periods(&db, g).await.is_empty() && periods(&db, x).await.is_empty());
    // 만료 시각이 지났는데 아직 EXPIRATION 이 안 온 active 도 새로 안 준다
    let late = user(&db).await;
    subscribe(&db, late, "pro_monthly", "active").await;
    sqlx::query(
        "UPDATE entitlements SET expires_at = now() - interval '1 minute' WHERE user_id = $1",
    )
    .bind(late)
    .execute(&db)
    .await
    .unwrap();
    pro_credits::sweep(&db).await.unwrap();
    assert!(periods(&db, late).await.is_empty());
}

#[tokio::test]
async fn 오래_끊겼다_다시_구독하면_지금부터_새_기간() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    sqlx::query(
        "UPDATE pro_credit_periods SET period_start = now() - interval '90 days',
                period_end = now() - interval '60 days' WHERE user_id = $1",
    )
    .bind(u)
    .execute(&db)
    .await
    .unwrap();
    pro_credits::sweep(&db).await.unwrap();
    let start_age: f64 = sqlx::query_scalar(
        "SELECT EXTRACT(EPOCH FROM now() - period_start)::float8 FROM pro_credit_periods WHERE user_id = $1 AND NOT closed",
    )
    .bind(u)
    .fetch_one(&db)
    .await
    .unwrap();
    assert!(start_age < 60.0, "빈 60일을 몰아 주지 않고 지금부터");
}

#[tokio::test]
async fn 운영자가_바꾼_원격_설정_값으로_준다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    sqlx::query("INSERT INTO remote_config (key, value) VALUES ('credits_monthly', '20')")
        .execute(&db)
        .await
        .unwrap();
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(bal(&db, u).await, 20);
}

#[tokio::test]
async fn 익명에서_계정으로_합쳐도_같은_기간에_두_번_받지_않고_산_크레딧을_거두지_않는다() {
    let db = common::fresh_db().await;
    let (anon, acct) = (user(&db).await, user(&db).await);
    subscribe(&db, anon, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    ledger(&db, anon, 30, "purchase", "anon-buy").await;
    sqlx::query(
        "INSERT INTO credit_ledger (user_id, delta, reason, idem_key) VALUES ($1, -3, 'ai_template', 'anon-job')",
    )
    .bind(anon)
    .execute(&db)
    .await
    .unwrap();
    let mut tx = db.begin().await.unwrap();
    bc_api::account::merge_anonymous(&mut tx, anon, acct)
        .await
        .unwrap();
    tx.commit().await.unwrap();
    assert_eq!(bal(&db, acct).await, 52);
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(
        bal(&db, acct).await,
        52,
        "합친 뒤 같은 기간 크레딧을 또 주지 않음"
    );
    assert_eq!(
        periods(&db, acct).await,
        vec![(22, false)],
        "익명에서 쓴 3개를 뺀 몫"
    );

    end_period(&db, acct).await;
    sqlx::query("UPDATE entitlements SET status = 'expired' WHERE user_id = $1")
        .bind(acct)
        .execute(&db)
        .await
        .unwrap();
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(
        bal(&db, acct).await,
        30,
        "남은 기간 몫 22만 거두고 산 30 은 그대로"
    );
}

#[tokio::test]
async fn 계정에_이미_열린_기간이_있으면_익명_쪽_기간은_닫아_남은_몫을_거둔다() {
    let db = common::fresh_db().await;
    let (anon, acct) = (user(&db).await, user(&db).await);
    subscribe(&db, anon, "pro_monthly", "active").await;
    subscribe(&db, acct, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    let mut tx = db.begin().await.unwrap();
    bc_api::account::merge_anonymous(&mut tx, anon, acct)
        .await
        .unwrap();
    tx.commit().await.unwrap();
    assert_eq!(bal(&db, acct).await, 25, "두 기기 몫을 둘 다 갖지 않음");
}

#[tokio::test]
async fn 계정을_지우면_열린_기간을_닫는다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    sqlx::query("UPDATE users SET deleted_at = now() WHERE id = $1")
        .bind(u)
        .execute(&db)
        .await
        .unwrap();
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!(periods(&db, u).await, vec![(25, true)]);
}

#[tokio::test]
async fn 남은_장수를_이번_달_몫과_산_것으로_나눠_보여준다() {
    let db = common::fresh_db().await;
    let u = user(&db).await;
    let d = pro_credits::detail(&db, u).await.unwrap();
    assert_eq!((d.period_left, d.period_total, d.bought), (0, 0, 0));
    assert!(d.period_ends_at.is_none());

    ledger(&db, u, 10, "purchase", "buy10").await;
    ledger(&db, u, -2, "ai_template", "before").await; // 기간 전에 쓴 것은 이번 몫과 무관
    subscribe(&db, u, "pro_monthly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    let d = pro_credits::detail(&db, u).await.unwrap();
    assert_eq!((d.period_left, d.period_total, d.bought), (25, 25, 8));
    assert!(d.period_ends_at.is_some());

    // 3장 쓰면 이번 달 몫에서 먼저 줄어든다.
    for i in 0..3 {
        credits::grant(&db, u, -1, "ai_template", None, &format!("use{i}"))
            .await
            .unwrap();
    }
    let d = pro_credits::detail(&db, u).await.unwrap();
    assert_eq!((d.period_left, d.bought), (22, 8));

    // 한 장 돌려받으면 몫으로 돌아간다.
    credits::grant(&db, u, 1, "ai_refund", None, "back1")
        .await
        .unwrap();
    let d = pro_credits::detail(&db, u).await.unwrap();
    assert_eq!((d.period_left, d.bought), (23, 8));

    // 몫보다 많이 쓰면 산 것에서 줄어든다.
    for i in 0..30 {
        credits::grant(&db, u, -1, "ai_template", None, &format!("more{i}"))
            .await
            .unwrap();
    }
    let d = pro_credits::detail(&db, u).await.unwrap();
    assert_eq!((d.period_left, d.bought), (0, 1));
}

#[tokio::test]
async fn pro_plus_는_월간_연간_모두_매달_80장() {
    let db = common::fresh_db().await;
    let (m, y) = (user(&db).await, user(&db).await);
    subscribe(&db, m, "pro_plus_monthly", "active").await;
    subscribe(&db, y, "pro_plus_yearly", "active").await;
    pro_credits::sweep(&db).await.unwrap();
    assert_eq!((bal(&db, m).await, bal(&db, y).await), (80, 80));
    for u in [m, y] {
        let len: f64 = sqlx::query_scalar(
            "SELECT EXTRACT(EPOCH FROM period_end - period_start)::float8 / 86400 FROM pro_credit_periods WHERE user_id = $1",
        )
        .bind(u)
        .fetch_one(&db)
        .await
        .unwrap();
        assert!((28.0..=31.0).contains(&len), "연간도 한 달마다: {len}일");
    }
}
