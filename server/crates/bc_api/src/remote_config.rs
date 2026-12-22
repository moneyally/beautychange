//! 원격 설정 (설계서 11.3). 키·형식의 원본은 `ssot/remote_config.yaml` 하나 → bc_tool 이 만든
//! `remote_config.g.json`. 표(`remote_config`)에는 운영자가 바꾼 값만 두고, 없으면 앱의 생성 기본값을 쓴다.
//!
//! - `GET /v1/config`: 아는 키 + 형식이 맞는 값만 내려준다 (표를 손으로 고쳐 틀린 값이 들어가도 앱으로 안 나감).
//! - `PUT/DELETE /v1/admin/config/{key}`: 운영자 토큰. 값을 넣을 때 같은 검사를 한다. 지우면 기본값으로 돌아감.
//!
//! 사진·사용자 정보와 무관한 값이라 기기 출입증 없이 읽는다.

use crate::{AppState, ai::reports::AdminAuth, error::ApiError};
use axum::{
    Json,
    extract::{Path, State},
    http::{StatusCode, header},
    response::IntoResponse,
};
use serde::Deserialize;
use serde_json::{Map, Value, json};
use std::sync::OnceLock;

/// 글자 값 상한 (A/B 이름 같은 짧은 값만 쓴다).
const STRING_MAX: usize = 200;

/// 앱이 이만큼은 다시 묻지 않아도 된다 (운영자가 바꾼 값이 퍼지는 데 걸리는 최대 시간).
pub const CACHE_SECONDS: u32 = 300;

#[derive(Deserialize)]
struct Spec {
    keys: Vec<KeySpec>,
}

#[derive(Deserialize)]
pub struct KeySpec {
    pub key: String,
    #[serde(rename = "type")]
    pub kind: String,
    pub default: Value,
}

/// SSOT 의 키 목록.
pub fn keys() -> &'static [KeySpec] {
    static S: OnceLock<Vec<KeySpec>> = OnceLock::new();
    S.get_or_init(|| {
        serde_json::from_str::<Spec>(include_str!("remote_config.g.json"))
            .expect("remote_config.g.json")
            .keys
    })
}

fn spec(key: &str) -> Option<&'static KeySpec> {
    keys().iter().find(|k| k.key == key)
}

/// 값이 그 키의 형식에 맞는지. double 은 정수 표기(600)도 받는다.
pub fn fits(kind: &str, v: &Value) -> bool {
    match kind {
        "bool" => v.is_boolean(),
        "int" => v.is_i64(),
        "double" => v.as_f64().is_some_and(f64::is_finite),
        "string" => v.as_str().is_some_and(|s| s.chars().count() <= STRING_MAX),
        _ => false,
    }
}

/// 앱에 내려줄 값: 표에 있는 것 중 아는 키 + 형식이 맞는 것만.
pub async fn values(db: &sqlx::PgPool) -> Result<Map<String, Value>, ApiError> {
    let rows: Vec<(String, Value)> = sqlx::query_as("SELECT key, value FROM remote_config")
        .fetch_all(db)
        .await?;
    let mut out = Map::new();
    for (key, value) in rows {
        match spec(&key) {
            Some(k) if fits(&k.kind, &value) => {
                out.insert(key, value);
            }
            Some(_) => tracing::warn!(key, "remote_config: 형식이 틀린 값이라 내려주지 않음"),
            None => tracing::warn!(key, "remote_config: SSOT 에 없는 키라 내려주지 않음"),
        }
    }
    Ok(out)
}

/// `GET /v1/config`
pub async fn get_config(State(state): State<AppState>) -> Result<impl IntoResponse, ApiError> {
    let values = values(&state.db).await?;
    Ok((
        [(
            header::CACHE_CONTROL,
            format!("public, max-age={CACHE_SECONDS}"),
        )],
        Json(json!({ "values": values })),
    ))
}

#[derive(Deserialize)]
pub struct SetValue {
    pub value: Value,
}

/// `PUT /v1/admin/config/{key}` — 모르는 키 404, 형식이 틀리면 400 bad_value.
pub async fn admin_set(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(key): Path<String>,
    Json(body): Json<SetValue>,
) -> Result<impl IntoResponse, ApiError> {
    let k = spec(&key).ok_or(ApiError::NotFound)?;
    if !fits(&k.kind, &body.value) {
        return Err(ApiError::BadRequest("bad_value"));
    }
    sqlx::query(
        "INSERT INTO remote_config (key, value) VALUES ($1, $2) \
         ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()",
    )
    .bind(&key)
    .bind(&body.value)
    .execute(&state.db)
    .await?;
    tracing::info!(key, "remote_config: 운영자가 값을 바꿈");
    Ok(StatusCode::NO_CONTENT)
}

/// `DELETE /v1/admin/config/{key}` — 기본값으로 되돌린다 (없던 값이어도 204).
pub async fn admin_reset(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(key): Path<String>,
) -> Result<impl IntoResponse, ApiError> {
    spec(&key).ok_or(ApiError::NotFound)?;
    sqlx::query("DELETE FROM remote_config WHERE key = $1")
        .bind(&key)
        .execute(&state.db)
        .await?;
    Ok(StatusCode::NO_CONTENT)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn 형식_검사() {
        assert!(fits("bool", &json!(true)));
        assert!(!fits("bool", &json!(1)));
        assert!(fits("int", &json!(3)));
        assert!(!fits("int", &json!(3.5)));
        assert!(!fits("int", &json!("3")));
        assert!(fits("double", &json!(600)));
        assert!(fits("double", &json!(0.35)));
        assert!(!fits("double", &json!("0.35")));
        assert!(fits("string", &json!("b")));
        assert!(!fits("string", &json!("x".repeat(STRING_MAX + 1))));
        assert!(!fits("map", &json!({})));
    }

    #[test]
    fn 생성_기본값은_자기_형식에_맞는다() {
        assert!(!keys().is_empty());
        for k in keys() {
            assert!(fits(&k.kind, &k.default), "{} 기본값", k.key);
        }
    }
}
