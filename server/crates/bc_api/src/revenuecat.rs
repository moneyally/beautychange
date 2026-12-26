//! RevenueCat 웹훅 (ADR 0025): 크레딧 구매·환불, PRO 상태.
//!
//! 근거 (RevenueCat 문서 integrations/webhooks, event-types-and-fields — 2026-12-22 확인):
//! - 본문 `{"api_version": "1.0", "event": {...}}`. 모르는 칸·새 이벤트 종류가 예고 없이 생길 수 있다 → 모르면 무시.
//! - 인증: 대시보드에 적은 Authorization 헤더 값을 매번 보낸다. 선택으로 HMAC 서명
//!   `X-RevenueCat-Webhook-Signature: t=<유닉스초>,v1=<hex>` = HMAC-SHA256(비밀, "<t>.<본문 원문>").
//! - 200 만 성공. 60초 안에 답해야 하고, 실패면 같은 `event.id` 로 5번까지 다시 보낸다. 드물게 중복도 온다.
//! - 소모품·평생 구매 = NON_RENEWING_PURCHASE. 환불 = CANCELLATION + cancel_reason CUSTOMER_SUPPORT.
//!   App Store 환불 취소 = REFUND_REVERSED.
//! - 사용자: app_user_id(마지막), original_app_user_id, aliases. 앱은 RevenueCat 에 우리 사용자 id 로 로그인한다.
//!
//! 처리 순서: 인증 → 이벤트를 표에 먼저 넣기(이미 있으면 끝, 같은 이벤트 두 번 처리 없음) → 처리 → 결과 적기.
//! 한 트랜잭션이라 처리 중 실패하면 표에도 안 남고 RevenueCat 이 다시 보낸다.

use crate::{AppState, error::ApiError};
use axum::{Json, body::Bytes, extract::State, http::HeaderMap};
use hmac::{Hmac, Mac};
use serde::Deserialize;
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use sqlx::PgConnection;
use std::{collections::HashMap, sync::OnceLock};
use uuid::Uuid;

/// 서명 시각이 이만큼 넘게 다르면 거절 (다시 보낸 요청은 시각을 새로 찍는다 — 문서).
pub const SIGNATURE_TOLERANCE_SECS: i64 = 300;

/// 웹훅 설정. 인증 값이 없으면 경로를 닫는다(404).
#[derive(Clone)]
pub struct Settings {
    /// Authorization 헤더 값의 sha256 (원문은 들고 다니지 않음).
    pub auth_hash: Vec<u8>,
    /// HMAC 서명 비밀. 있으면 서명도 꼭 맞아야 한다.
    pub hmac_secret: Option<Vec<u8>>,
    /// 샌드박스(시험 구매) 이벤트도 크레딧·PRO 로 반영할지. 운영 서버는 false.
    pub accept_sandbox: bool,
}

impl Settings {
    pub fn new(auth: &str, hmac_secret: Option<&str>, accept_sandbox: bool) -> Self {
        Self {
            auth_hash: Sha256::digest(auth.as_bytes()).to_vec(),
            hmac_secret: hmac_secret.map(|s| s.as_bytes().to_vec()),
            accept_sandbox,
        }
    }
}

// ───────────── 상품표 (ssot/entitlements.yaml → bc_tool → products.g.json) ─────────────

#[derive(Debug, Clone, Deserialize)]
pub struct Product {
    pub id: String,
    #[serde(rename = "type")]
    pub kind: String,
    #[serde(default)]
    pub credits: i64,
    pub entitlement: Option<String>,
    pub store_ids: Vec<String>,
}

#[derive(Deserialize)]
struct ProductFile {
    products: Vec<Product>,
}

/// 스토어 상품 id → 상품.
pub fn products() -> &'static HashMap<String, Product> {
    static P: OnceLock<HashMap<String, Product>> = OnceLock::new();
    P.get_or_init(|| {
        let f: ProductFile =
            serde_json::from_str(include_str!("products.g.json")).expect("products.g.json");
        let mut m = HashMap::new();
        for p in f.products {
            for id in &p.store_ids {
                m.insert(id.clone(), p.clone());
            }
        }
        m
    })
}

// ───────────── 이벤트 ─────────────

#[derive(Debug, Deserialize)]
struct Body {
    event: Event,
}

#[derive(Debug, Deserialize)]
struct Event {
    id: String,
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    app_user_id: Option<String>,
    #[serde(default)]
    original_app_user_id: Option<String>,
    #[serde(default)]
    aliases: Vec<String>,
    #[serde(default)]
    transferred_to: Vec<String>,
    #[serde(default)]
    product_id: Option<String>,
    #[serde(default)]
    transaction_id: Option<String>,
    #[serde(default)]
    environment: Option<String>,
    #[serde(default)]
    cancel_reason: Option<String>,
    #[serde(default)]
    event_timestamp_ms: Option<i64>,
    #[serde(default)]
    expiration_at_ms: Option<i64>,
    #[serde(default)]
    grace_period_expiration_at_ms: Option<i64>,
    #[serde(default)]
    quantity: Option<i64>,
}

/// 처리 결과 (표 `outcome` 칸·응답에 그대로).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Outcome {
    Granted,
    Revoked,
    Entitlement,
    Duplicate,
    Ignored,
    NoUser,
    UnknownProduct,
    Test,
    Sandbox,
}

impl Outcome {
    pub fn as_str(self) -> &'static str {
        match self {
            Outcome::Granted => "granted",
            Outcome::Revoked => "revoked",
            Outcome::Entitlement => "entitlement",
            Outcome::Duplicate => "duplicate",
            Outcome::Ignored => "ignored",
            Outcome::NoUser => "no_user",
            Outcome::UnknownProduct => "unknown_product",
            Outcome::Test => "test",
            Outcome::Sandbox => "sandbox",
        }
    }
}

/// POST /v1/webhooks/revenuecat
pub async fn webhook(
    State(state): State<AppState>,
    headers: HeaderMap,
    body: Bytes,
) -> Result<Json<Value>, ApiError> {
    let settings = state.revenuecat.as_deref().ok_or(ApiError::NotFound)?;
    authorize(settings, &headers, &body, chrono::Utc::now().timestamp())?;
    let raw: Value =
        serde_json::from_slice(&body).map_err(|_| ApiError::BadRequest("bad_request"))?;
    let parsed: Body =
        serde_json::from_value(raw.clone()).map_err(|_| ApiError::BadRequest("bad_request"))?;
    let outcome = process(&state.db, settings, parsed.event, &raw).await?;
    Ok(Json(json!({ "ok": true, "outcome": outcome.as_str() })))
}

/// Authorization 헤더(필수)와 HMAC 서명(설정했으면)을 본다. [now] = 지금 유닉스초.
pub fn authorize(s: &Settings, headers: &HeaderMap, body: &[u8], now: i64) -> Result<(), ApiError> {
    let got = headers
        .get(axum::http::header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
        .ok_or(ApiError::Unauthorized)?;
    // 해시끼리 비교 — 길이·앞부분이 같은지로 시간이 새지 않게.
    if Sha256::digest(got.as_bytes())[..] != s.auth_hash[..] {
        return Err(ApiError::Unauthorized);
    }
    let Some(secret) = &s.hmac_secret else {
        return Ok(());
    };
    let sig = headers
        .get("x-revenuecat-webhook-signature")
        .and_then(|v| v.to_str().ok())
        .ok_or(ApiError::Unauthorized)?;
    let (mut t, mut v1) = (None, None);
    for part in sig.split(',') {
        match part.trim().split_once('=') {
            Some(("t", x)) => t = x.parse::<i64>().ok(),
            Some(("v1", x)) => v1 = hex::decode(x).ok(),
            _ => {}
        }
    }
    let (Some(t), Some(v1)) = (t, v1) else {
        return Err(ApiError::Unauthorized);
    };
    if (now - t).abs() > SIGNATURE_TOLERANCE_SECS {
        return Err(ApiError::Unauthorized);
    }
    let mut mac = Hmac::<Sha256>::new_from_slice(secret).map_err(|_| ApiError::Unauthorized)?;
    mac.update(t.to_string().as_bytes());
    mac.update(b".");
    mac.update(body);
    mac.verify_slice(&v1).map_err(|_| ApiError::Unauthorized)
}

async fn process(
    db: &sqlx::PgPool,
    s: &Settings,
    e: Event,
    raw: &Value,
) -> Result<Outcome, ApiError> {
    let mut tx = db.begin().await?;
    // 먼저 자리를 잡는다. 이미 있으면(재시도·중복) 아무것도 안 한다.
    let fresh = sqlx::query(
        "INSERT INTO revenuecat_events (id, type, product_id, environment, outcome, raw)
         VALUES ($1, $2, $3, $4, 'pending', $5) ON CONFLICT (id) DO NOTHING",
    )
    .bind(&e.id)
    .bind(&e.kind)
    .bind(&e.product_id)
    .bind(&e.environment)
    .bind(raw)
    .execute(&mut *tx)
    .await?
    .rows_affected()
        == 1;
    if !fresh {
        return Ok(Outcome::Duplicate);
    }
    let user = find_user(&mut tx, &e).await?;
    let outcome = apply(&mut tx, s, &e, user).await?;
    sqlx::query("UPDATE revenuecat_events SET outcome = $2, user_id = $3 WHERE id = $1")
        .bind(&e.id)
        .bind(outcome.as_str())
        .bind(user)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    if matches!(outcome, Outcome::NoUser | Outcome::UnknownProduct) {
        // 돈은 받았는데 줄 곳을 모르는 경우 — 운영자가 표를 보고 손으로 처리한다.
        tracing::warn!(event = %e.id, kind = %e.kind, outcome = outcome.as_str(), "RevenueCat 이벤트를 반영하지 못함");
    }
    Ok(outcome)
}

/// 이 이벤트의 우리 사용자. 앱은 RevenueCat 에 우리 사용자 id(uuid)로 로그인하므로 그 id 를 찾는다.
/// TRANSFER 는 받는 쪽(transferred_to)만 본다.
async fn find_user(tx: &mut PgConnection, e: &Event) -> Result<Option<Uuid>, sqlx::Error> {
    let names: Vec<&String> = if e.kind == "TRANSFER" {
        e.transferred_to.iter().collect()
    } else {
        e.app_user_id
            .iter()
            .chain(e.original_app_user_id.iter())
            .chain(e.aliases.iter())
            .collect()
    };
    let ids: Vec<Uuid> = names
        .iter()
        .filter_map(|n| Uuid::parse_str(n).ok())
        .collect();
    // 환불은 그 크레딧을 받은 사람에게서 뺀다 (그 사이 스토어 계정이 다른 사람에게 옮겨졌어도).
    if e.kind == "CANCELLATION" || e.kind == "REFUND_REVERSED" {
        let buyer: Option<Uuid> = sqlx::query_scalar(
            "SELECT user_id FROM credit_ledger WHERE idem_key = 'rc:buy:' || $1",
        )
        .bind(e.transaction_id.as_deref().unwrap_or_default())
        .fetch_optional(&mut *tx)
        .await?;
        if let Some(buyer) = buyer {
            return living(tx, &[buyer]).await;
        }
    }
    living(tx, &ids).await
}

/// 앞에서부터 처음 살아 있는 사용자. 익명일 때 번호로 온 소식은 합쳐진 계정으로 따라간다.
async fn living(tx: &mut PgConnection, ids: &[Uuid]) -> Result<Option<Uuid>, sqlx::Error> {
    sqlx::query_scalar(
        "WITH RECURSIVE f AS (
             SELECT u.id, u.merged_into, u.deleted_at, a.n, 0 AS hop
               FROM unnest($1::uuid[]) WITH ORDINALITY a(id, n) JOIN users u ON u.id = a.id
             UNION ALL
             SELECT u.id, u.merged_into, u.deleted_at, f.n, f.hop + 1
               FROM f JOIN users u ON u.id = f.merged_into WHERE f.hop < 8)
         SELECT id FROM f WHERE deleted_at IS NULL ORDER BY n, hop LIMIT 1",
    )
    .bind(ids)
    .fetch_optional(&mut *tx)
    .await
}

async fn apply(
    tx: &mut PgConnection,
    s: &Settings,
    e: &Event,
    user: Option<Uuid>,
) -> Result<Outcome, sqlx::Error> {
    if e.kind == "TEST" {
        return Ok(Outcome::Test);
    }
    if e.environment.as_deref() == Some("SANDBOX") && !s.accept_sandbox {
        return Ok(Outcome::Sandbox);
    }
    let Some(product) = e.product_id.as_deref().and_then(|p| products().get(p)) else {
        return Ok(match e.kind.as_str() {
            // 상품이 붙는 이벤트인데 표에 없으면 운영자가 봐야 한다.
            "NON_RENEWING_PURCHASE" | "INITIAL_PURCHASE" | "RENEWAL" | "CANCELLATION" => {
                Outcome::UnknownProduct
            }
            _ => Outcome::Ignored,
        });
    };
    let Some(user) = user else {
        return Ok(Outcome::NoUser);
    };
    // 크레딧 상품: 산 만큼 넣고, 환불되면 뺀다 (이미 썼으면 잔액이 0 아래로 — 다음 충전에서 메운다).
    if product.credits > 0 {
        let Some(txn) = e.transaction_id.as_deref().filter(|t| !t.is_empty()) else {
            return Ok(Outcome::Ignored);
        };
        let amount = product.credits * e.quantity.unwrap_or(1).clamp(1, 100);
        let (delta, reason, key) = match (e.kind.as_str(), e.cancel_reason.as_deref()) {
            ("NON_RENEWING_PURCHASE", _) => (amount, "purchase", format!("rc:buy:{txn}")),
            ("CANCELLATION", Some("CUSTOMER_SUPPORT")) => {
                (-amount, "refund", format!("rc:refund:{txn}"))
            }
            ("REFUND_REVERSED", _) => (amount, "refund_reversed", format!("rc:refund_rev:{txn}")),
            _ => return Ok(Outcome::Ignored),
        };
        sqlx::query(
            "INSERT INTO credit_ledger (user_id, delta, reason, idem_key)
             VALUES ($1, $2, $3, $4) ON CONFLICT (idem_key) DO NOTHING",
        )
        .bind(user)
        .bind(delta)
        .bind(reason)
        .bind(key)
        .execute(&mut *tx)
        .await?;
        return Ok(if delta > 0 {
            Outcome::Granted
        } else {
            Outcome::Revoked
        });
    }
    // 이용 권한(PRO): 상태만 적는다. 앱은 지금도 RevenueCat SDK 로 PRO 를 판단하고, 이 표는 서버 쪽 판단용.
    let Some(ent) = product.entitlement.as_deref() else {
        return Ok(Outcome::Ignored);
    };
    let at_ms = |ms: Option<i64>| ms.and_then(chrono::DateTime::from_timestamp_millis);
    let (status, expires) = match (e.kind.as_str(), e.cancel_reason.as_deref()) {
        (
            "INITIAL_PURCHASE"
            | "RENEWAL"
            | "UNCANCELLATION"
            | "PRODUCT_CHANGE"
            | "SUBSCRIPTION_EXTENDED"
            | "NON_RENEWING_PURCHASE"
            | "REFUND_REVERSED",
            _,
        ) => ("active", at_ms(e.expiration_at_ms)),
        ("CANCELLATION", Some("CUSTOMER_SUPPORT")) => ("refunded", None),
        ("EXPIRATION", _) => ("expired", at_ms(e.expiration_at_ms)),
        ("BILLING_ISSUE", _) => ("grace", at_ms(e.grace_period_expiration_at_ms)),
        ("SUBSCRIPTION_PAUSED", _) => ("paused", at_ms(e.expiration_at_ms)),
        // 자동 갱신만 끈 해지 등: 기간 끝까지는 그대로라 바꿀 것이 없다 (EXPIRATION 이 따로 온다).
        _ => return Ok(Outcome::Ignored),
    };
    let event_at = at_ms(e.event_timestamp_ms).unwrap_or_else(chrono::Utc::now);
    if status == "refunded" {
        // 예전에 쓰던 다른 상품의 환불이 지금 살아 있는 구독을 끄지 않게.
        let other: bool = sqlx::query_scalar(
            "SELECT EXISTS (SELECT 1 FROM entitlements WHERE user_id = $1 AND product = $2
                AND status IN ('active', 'grace') AND plan <> $3)",
        )
        .bind(user)
        .bind(ent)
        .bind(&product.id)
        .fetch_one(&mut *tx)
        .await?;
        if other {
            return Ok(Outcome::Ignored);
        }
    }
    // 어떤 상품으로 PRO 인지 (기간 크레딧 수, ADR 0030). PRODUCT_CHANGE 는 다음 갱신부터 적용이라 그대로 둔다
    // (RevenueCat 문서: 이 이벤트가 새 구독이 바로 적용된다는 뜻은 아니다 — 새 상품은 RENEWAL 로 온다).
    let plan = (e.kind != "PRODUCT_CHANGE").then_some(product.id.as_str());
    sqlx::query(
        "INSERT INTO entitlements (user_id, product, status, expires_at, source, event_at, updated_at, plan)
         VALUES ($1, $2, $3, $4, 'revenuecat', $5, now(), $6)
         ON CONFLICT (user_id, product) DO UPDATE
           SET status = EXCLUDED.status, expires_at = EXCLUDED.expires_at,
               event_at = EXCLUDED.event_at, updated_at = now(),
               plan = COALESCE(EXCLUDED.plan, entitlements.plan)
           WHERE entitlements.event_at IS NULL OR entitlements.event_at <= EXCLUDED.event_at",
    )
    .bind(user)
    .bind(ent)
    .bind(status)
    .bind(expires)
    .bind(event_at)
    .bind(plan)
    .execute(&mut *tx)
    .await?;
    if status == "refunded" {
        // 이번 기간에 준 크레딧은 지금 거둔다. 곧 뒤따르는 EXPIRATION 이 상태를 '끝남'으로 덮기 때문에
        // 정리 작업이 보고 거두기를 기다리면 놓친다.
        crate::pro_credits::close_open(tx, user).await?;
    }
    Ok(Outcome::Entitlement)
}
