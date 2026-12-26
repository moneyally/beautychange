//! 서버로 내는 필터 (ADR 0071): 앱 업데이트 없이 새 필터를 낸다.
//!
//! - `GET /v1/filters` 지금 목록 (ETag, 안 바뀌었으면 304). 앱은 켤 때 묻고, 받은 것은 다음 실행부터 보인다.
//! - `GET /v1/luts/{sha256}.png` 색표 파일. 이름이 내용의 해시라 한 번 받으면 다시 받을 일이 없다.
//! - `PUT /v1/admin/luts/{sha256}.png`, `PUT /v1/admin/filters` 운영자 토큰. `bc_tool filters push` 가 올린다.
//!
//! 필터는 색표(데이터)와 값뿐이고 실행되는 코드는 없다. 목록 판은 번호가 늘기만 하고,
//! 한 번 낸 필터는 목록에서 빠지지 않는다(숨김만) — 그 필터로 만든 작업이 계속 그려지게.
//! 색표 파일도 지우지 않는다.

use crate::{AppState, ai::reports::AdminAuth, error::ApiError};
use axum::{
    Json,
    body::{Body, Bytes},
    extract::{Path, State},
    http::{HeaderMap, StatusCode, header},
    response::{IntoResponse, Response},
};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use std::collections::HashSet;

/// 색표 한 장 상한 (33³ 16비트 PNG 는 100KB 남짓).
pub const LUT_MAX_BYTES: usize = 256_000;

/// 색표 크기. 앱 filterLutSize 와 같다.
pub const LUT_SIZE: u32 = 33;

/// 목록 한 판에 넣을 수 있는 필터 수.
pub const MAX_FILTERS: usize = 300;

/// 앱이 목록을 다시 묻지 않아도 되는 시간.
pub const CACHE_SECONDS: u32 = 300;

fn key(sha256: &str) -> String {
    format!("luts/{sha256}.png")
}

fn is_sha(s: &str) -> bool {
    s.len() == 64
        && s.bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

fn sha_of_file(file: &str) -> Option<&str> {
    file.strip_suffix(".png").filter(|s| is_sha(s))
}

fn matches(headers: &HeaderMap, etag: &str) -> bool {
    headers
        .get(header::IF_NONE_MATCH)
        .and_then(|v| v.to_str().ok())
        .is_some_and(|v| {
            v.split(',')
                .any(|t| t.trim().trim_start_matches("W/") == etag)
        })
}

/// 33³ 색표 PNG 인지 머리만 본다: 1089×33, 16비트 RGB. 그림을 풀지는 않는다.
pub fn is_lut_png(b: &[u8]) -> bool {
    if b.len() < 33 || &b[..8] != b"\x89PNG\r\n\x1a\n" || &b[12..16] != b"IHDR" {
        return false;
    }
    let w = u32::from_be_bytes([b[16], b[17], b[18], b[19]]);
    let h = u32::from_be_bytes([b[20], b[21], b[22], b[23]]);
    w == LUT_SIZE * LUT_SIZE && h == LUT_SIZE && b[24] == 16 && b[25] == 2
}

async fn latest(state: &AppState) -> Result<Option<(i64, Value)>, ApiError> {
    Ok(sqlx::query_as::<_, (i64, Value)>(
        "SELECT version, body FROM filter_manifests ORDER BY version DESC LIMIT 1",
    )
    .fetch_optional(&state.db)
    .await?)
}

/// `GET /v1/filters`
pub async fn list(State(state): State<AppState>, headers: HeaderMap) -> Result<Response, ApiError> {
    let body = match latest(&state).await? {
        Some((_, body)) => body.to_string(),
        None => json!({ "version": 0, "filters": [] }).to_string(),
    };
    let etag = format!("\"{}\"", hex::encode(Sha256::digest(&body)));
    let head = [
        (header::ETAG, etag.clone()),
        (
            header::CACHE_CONTROL,
            format!("public, max-age={CACHE_SECONDS}"),
        ),
        (header::CONTENT_TYPE, "application/json".into()),
    ];
    if matches(&headers, &etag) {
        return Ok((StatusCode::NOT_MODIFIED, head).into_response());
    }
    Ok((head, body).into_response())
}

/// `GET /v1/luts/{sha256}.png`
pub async fn lut(
    State(state): State<AppState>,
    Path(file): Path<String>,
    headers: HeaderMap,
) -> Result<Response, ApiError> {
    let sha = sha_of_file(&file).ok_or(ApiError::NotFound)?;
    let etag = format!("\"{sha}\"");
    let head = [
        (header::ETAG, etag.clone()),
        (
            header::CACHE_CONTROL,
            "public, max-age=31536000, immutable".into(),
        ),
        (header::CONTENT_TYPE, "image/png".into()),
        (header::X_CONTENT_TYPE_OPTIONS, "nosniff".into()),
    ];
    if matches(&headers, &etag) {
        return Ok((StatusCode::NOT_MODIFIED, head).into_response());
    }
    let bytes = state
        .media
        .get(&key(sha))
        .await?
        .ok_or(ApiError::NotFound)?;
    Ok((head, Body::from(bytes)).into_response())
}

/// `PUT /v1/admin/luts/{sha256}.png` — 몸통이 PNG 그대로. 같은 것을 또 올려도 된다.
pub async fn admin_put_lut(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(file): Path<String>,
    body: Bytes,
) -> Result<impl IntoResponse, ApiError> {
    let sha = sha_of_file(&file).ok_or(ApiError::BadRequest("bad_lut"))?;
    if body.len() > LUT_MAX_BYTES {
        return Err(ApiError::TooLarge);
    }
    if !is_lut_png(&body) {
        return Err(ApiError::UnsupportedMedia);
    }
    if hex::encode(Sha256::digest(&body)) != sha {
        return Err(ApiError::BadRequest("lut_hash_mismatch"));
    }
    state.media.put(&key(sha), &body).await?;
    Ok(StatusCode::NO_CONTENT)
}

fn slug(s: &str, max: usize) -> bool {
    (1..=max).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

/// 필터 한 줄의 모양. 값의 뜻(효과 이름·카테고리)은 앱이 다시 본다 — 앱이 모르는 값이면 그 필터만 앱이 뺀다.
fn check_filter(f: &Value) -> Result<(String, Vec<String>), &'static str> {
    let id = f["id"]
        .as_str()
        .filter(|s| slug(s, 60))
        .ok_or("bad_filter")?;
    let category = f["category"]
        .as_str()
        .filter(|s| slug(s, 30))
        .ok_or("bad_filter")?;
    if !id.starts_with(&format!("{category}_")) {
        return Err("bad_filter");
    }
    let version = f["version"].as_str().ok_or("bad_filter")?;
    let mut parts = version.split('.');
    let num =
        |p: Option<&str>| p.is_some_and(|s| !s.is_empty() && s.bytes().all(|b| b.is_ascii_digit()));
    if !(num(parts.next()) && num(parts.next()) && parts.next().is_none()) {
        return Err("bad_filter");
    }
    let ko = f["name"]["ko"].as_str().unwrap_or("");
    if ko.trim().is_empty() || ko.chars().count() > 20 {
        return Err("bad_filter");
    }
    let rear = f["intensity"]["rear"].as_i64().ok_or("bad_filter")?;
    if !(0..=100).contains(&rear) {
        return Err("bad_filter");
    }
    let mut luts = vec![
        f["sha256"]
            .as_str()
            .filter(|s| is_sha(s))
            .ok_or("bad_filter")?
            .to_owned(),
    ];
    if let Some(front) = f.get("front_sha256").filter(|v| !v.is_null()) {
        luts.push(
            front
                .as_str()
                .filter(|s| is_sha(s))
                .ok_or("bad_filter")?
                .to_owned(),
        );
    }
    Ok((id.to_owned(), luts))
}

/// `PUT /v1/admin/filters` — 새 목록 판. 번호는 지금보다 커야 하고, 전에 낸 필터는 모두 남아 있어야 한다.
pub async fn admin_put_manifest(
    State(state): State<AppState>,
    _: AdminAuth,
    Json(body): Json<Value>,
) -> Result<impl IntoResponse, ApiError> {
    let version = body["version"]
        .as_i64()
        .filter(|v| *v > 0)
        .ok_or(ApiError::BadRequest("bad_manifest"))?;
    let list = body["filters"]
        .as_array()
        .ok_or(ApiError::BadRequest("bad_manifest"))?;
    if list.len() > MAX_FILTERS || body.as_object().is_some_and(|o| o.len() != 2) {
        return Err(ApiError::BadRequest("bad_manifest"));
    }
    let mut ids = HashSet::new();
    for f in list {
        let (id, luts) = check_filter(f).map_err(ApiError::BadRequest)?;
        if !ids.insert(id) {
            return Err(ApiError::BadRequest("duplicate_filter"));
        }
        for sha in luts {
            if state.media.get(&key(&sha)).await?.is_none() {
                return Err(ApiError::BadRequest("lut_missing"));
            }
        }
    }
    let mut tx = state.db.begin().await?;
    // 동시에 두 번 올려도 번호가 꼬이지 않게 표를 잡는다.
    sqlx::query("LOCK TABLE filter_manifests IN EXCLUSIVE MODE")
        .execute(&mut *tx)
        .await?;
    let old: Option<(i64, Value)> =
        sqlx::query_as("SELECT version, body FROM filter_manifests ORDER BY version DESC LIMIT 1")
            .fetch_optional(&mut *tx)
            .await?;
    if let Some((old_version, old_body)) = old {
        if version <= old_version {
            return Err(ApiError::Conflict("manifest_version_old"));
        }
        let gone = old_body["filters"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|f| f["id"].as_str())
            .any(|id| !ids.contains(id));
        if gone {
            return Err(ApiError::BadRequest("filter_removed"));
        }
    }
    sqlx::query("INSERT INTO filter_manifests (version, body) VALUES ($1, $2)")
        .bind(version)
        .bind(&body)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    Ok(Json(json!({ "version": version })))
}
