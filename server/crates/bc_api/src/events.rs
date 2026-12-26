//! 분석 이벤트 (ADR 0047). 이름·속성의 원본은 `ssot/tracking_plan.yaml` 하나 → bc_tool 이 만든 `events.g.json`.
//!
//! - `POST /v1/events`: 아는 이름 + 형식이 맞는 속성만 넣는다. 모르는 것은 그 이벤트만 버린다
//!   (앱과 서버의 판이 달라도 나머지는 들어가게).
//! - 누구인지 알 수 있는 값은 받지 않는다: 출입증을 보지 않고, 주소(IP)도 남기지 않는다. `session` 은 앱을 켤 때마다 새 번호.
//! - 출입증이 없는 길이라 1분에 받는 수를 주소마다·서버 전체로 묶고, 표가 [`TABLE_MAX_BYTES`] 를 넘으면 새로 받지 않는다
//!   (디스크를 채워 다른 것까지 멈추지 못하게). 주소는 메모리에서 세기만 한다.

use crate::{
    AppState,
    error::ApiError,
    limits::{self, Limits},
};
use axum::{
    Extension, Json,
    extract::State,
    http::{HeaderMap, StatusCode},
    response::IntoResponse,
};
use serde::Deserialize;
use serde_json::{Map, Value};
use std::{
    collections::HashMap,
    sync::{
        Arc, OnceLock,
        atomic::{AtomicBool, Ordering},
    },
};
use uuid::Uuid;

/// 한 번에 받는 이벤트 수·본문 크기.
pub const BATCH_MAX: usize = 50;
pub const BODY_MAX: usize = 64 * 1024;
/// 서버 전체가 1분에 받는 이벤트 수.
pub const PER_MINUTE: usize = 6000;
/// 글자 속성 상한 (도구·필터 이름 같은 짧은 값만 있다).
const TEXT_MAX: usize = 64;
const LIST_MAX: usize = 64;
/// 이벤트 하나의 속성을 다 합친 크기.
const PROPS_MAX: usize = 1024;
/// 이벤트 표가 디스크에서 차지할 수 있는 크기.
pub const TABLE_MAX_BYTES: i64 = 2 << 30;
/// 표가 가득 찼다 (정리 작업이 재서 적는다).
static FULL: AtomicBool = AtomicBool::new(false);
/// 앱이 못 보내고 들고 있을 수 있는 시간. 이보다 옛날이면 이만큼 전으로 적는다.
const AGO_MAX_MS: i64 = 24 * 60 * 60 * 1000;

#[derive(Deserialize)]
struct Spec {
    events: HashMap<String, HashMap<String, PropSpec>>,
}

#[derive(Deserialize)]
struct PropSpec {
    #[serde(rename = "type")]
    kind: String,
    #[serde(default)]
    values: Vec<String>,
}

fn spec() -> &'static Spec {
    static S: OnceLock<Spec> = OnceLock::new();
    S.get_or_init(|| serde_json::from_str(include_str!("events.g.json")).expect("events.g.json"))
}

impl PropSpec {
    fn fits(&self, v: &Value) -> bool {
        // 글자 속성은 도구·필터·상품·비율 이름뿐이다 — 사람이 적은 글이 들어올 자리가 아니다.
        let short = |v: &Value| {
            v.as_str().is_some_and(|s| {
                s.len() <= TEXT_MAX
                    && s.bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b"_-.:/".contains(&b))
            })
        };
        match self.kind.as_str() {
            "string" => short(v),
            "int" => v.is_i64(),
            "bool" => v.is_boolean(),
            "enum" => v
                .as_str()
                .is_some_and(|s| self.values.iter().any(|x| x == s)),
            "string_list" => v
                .as_array()
                .is_some_and(|a| a.len() <= LIST_MAX && a.iter().all(short)),
            _ => false,
        }
    }
}

/// 추적 계획에 있는 이름이고 속성이 빠짐없이·남김없이 맞는가.
pub fn known(name: &str, props: &Map<String, Value>) -> bool {
    spec().events.get(name).is_some_and(|want| {
        want.len() == props.len()
            && want
                .iter()
                .all(|(k, p)| props.get(k).is_some_and(|v| p.fits(v)))
            && serde_json::to_string(props).is_ok_and(|s| s.len() <= PROPS_MAX)
    })
}

#[derive(Deserialize)]
pub struct Batch {
    pub session: Uuid,
    pub events: Vec<Event>,
}

#[derive(Deserialize)]
pub struct Event {
    pub name: String,
    #[serde(default)]
    pub props: Map<String, Value>,
    /// 보내는 지금보다 얼마나 전인가. 기기 시계를 믿지 않는다.
    #[serde(default)]
    pub ago_ms: i64,
}

/// `POST /v1/events` — 204. 너무 많으면 400 bad_request, 1분 상한을 넘으면 429.
pub async fn collect(
    State(state): State<AppState>,
    Extension(limits): Extension<Arc<Limits>>,
    headers: HeaderMap,
    Json(batch): Json<Batch>,
) -> Result<impl IntoResponse, ApiError> {
    if batch.events.len() > BATCH_MAX {
        return Err(ApiError::BadRequest("bad_request"));
    }
    let n = batch.events.len();
    let from = limits::address(&headers);
    // 주소부터 센다: 한 사람이 넘치게 보내도 서버 전체 몫을 못 쓰게.
    if from.is_some_and(|ip| !limits.events.take(&ip, n)) || !limits.events_all.take("", n) {
        return Err(ApiError::TooManyAttempts);
    }
    if FULL.load(Ordering::Relaxed) {
        return Ok(StatusCode::NO_CONTENT);
    }
    let kept: Vec<Event> = batch
        .events
        .into_iter()
        .filter(|e| known(&e.name, &e.props))
        .collect();
    if !kept.is_empty() {
        let names: Vec<&str> = kept.iter().map(|e| e.name.as_str()).collect();
        let props: Vec<Value> = kept
            .iter()
            .map(|e| Value::Object(e.props.clone()))
            .collect();
        let ago: Vec<i64> = kept.iter().map(|e| e.ago_ms.clamp(0, AGO_MAX_MS)).collect();
        sqlx::query(
            "INSERT INTO events (session, name, props, ts)
             SELECT $1, name, props, now() - ago * interval '1 millisecond'
             FROM unnest($2::text[], $3::jsonb[], $4::bigint[]) AS e(name, props, ago)",
        )
        .bind(batch.session)
        .bind(&names)
        .bind(&props)
        .bind(&ago)
        .execute(&state.db)
        .await?;
    }
    Ok(StatusCode::NO_CONTENT)
}

/// 이벤트 표가 [max] 바이트를 넘었나.
pub async fn too_big(db: &sqlx::PgPool, max: i64) -> sqlx::Result<bool> {
    let bytes: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(pg_total_relation_size(relid)), 0)::bigint FROM pg_partition_tree('events')",
    )
    .fetch_one(db)
    .await?;
    Ok(bytes > max)
}

/// 새 이벤트를 받을지 말지 (true = 안 받는다).
pub fn pause(full: bool) {
    if FULL.swap(full, Ordering::Relaxed) != full {
        tracing::error!(full, "이벤트 표 크기 상한");
    }
}

/// 보관 기간이 지난 이벤트를 지운다 (개인정보 처리방침 제4조). 지운 수를 돌려준다.
pub async fn sweep(db: &sqlx::PgPool, keep_days: i32) -> sqlx::Result<u64> {
    Ok(
        sqlx::query("DELETE FROM events WHERE ts < now() - make_interval(days => $1)")
            .bind(keep_days)
            .execute(db)
            .await?
            .rows_affected(),
    )
}
