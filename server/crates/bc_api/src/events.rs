//! 분석 이벤트 (ADR 0047). 이름·속성의 원본은 `ssot/tracking_plan.yaml` 하나 → bc_tool 이 만든 `events.g.json`.
//!
//! - `POST /v1/events`: 아는 이름 + 형식이 맞는 속성만 넣는다. 모르는 것은 그 이벤트만 버린다
//!   (앱과 서버의 판이 달라도 나머지는 들어가게).
//! - 누구인지 알 수 있는 값은 받지 않는다: 출입증을 보지 않고, 주소(IP)도 남기지 않는다. `session` 은 앱을 켤 때마다 새 번호.
//! - 출입증이 없는 길이라 1분에 받는 수를 서버 전체로 묶는다.

use crate::{AppState, error::ApiError};
use axum::{Json, extract::State, http::StatusCode, response::IntoResponse};
use serde::Deserialize;
use serde_json::{Map, Value};
use std::{
    collections::HashMap,
    sync::{Mutex, OnceLock},
    time::Instant,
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
        let short = |v: &Value| v.as_str().is_some_and(|s| s.chars().count() <= TEXT_MAX);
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
    Json(batch): Json<Batch>,
) -> Result<impl IntoResponse, ApiError> {
    if batch.events.len() > BATCH_MAX {
        return Err(ApiError::BadRequest("bad_request"));
    }
    if !allow(batch.events.len()) {
        return Err(ApiError::TooManyAttempts);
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

fn allow(n: usize) -> bool {
    static WINDOW: Mutex<Option<(Instant, usize)>> = Mutex::new(None);
    let mut w = WINDOW.lock().unwrap_or_else(|e| e.into_inner());
    let (start, used) = match *w {
        Some((t, used)) if t.elapsed().as_secs() < 60 => (t, used),
        _ => (Instant::now(), 0),
    };
    let ok = used + n <= PER_MINUTE;
    *w = Some((start, if ok { used + n } else { used }));
    ok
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
