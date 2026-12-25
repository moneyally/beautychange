//! 견본 사진 (ADR 0043): 필터·카메라 카드에 보여 주는 공개 사진을 앱 업데이트 없이 바꾼다.
//!
//! - `GET /v1/samples` 목록 (ETag, 안 바뀌었으면 304), `GET /v1/media/{sha256}.webp` 파일.
//!   파일 이름이 내용의 해시라 한 번 받으면 다시 받을 일이 없다.
//! - `PUT/DELETE /v1/admin/samples/{id}` 운영자 토큰. 저장소의 `content/samples` 를 `bc_tool samples push` 가 올린다.
//!
//! 사용자 사진은 이 길로 오지 않는다. 허락은 저작권 포기(CC0)와 우리가 만든 것만 받는다.

use crate::{AppState, ai::reports::AdminAuth, error::ApiError, storage::ImageKind};
use axum::{
    Json,
    body::Body,
    extract::{Path, State},
    http::{HeaderMap, StatusCode, header},
    response::{IntoResponse, Response},
};
use base64::{Engine, engine::general_purpose::STANDARD};
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::{Digest, Sha256};

/// 견본 한 장 상한. 카드 그림이라 작아야 한다 (데이터·배터리).
pub const MAX_BYTES: usize = 300_000;

/// 앱이 목록을 다시 묻지 않아도 되는 시간.
pub const CACHE_SECONDS: u32 = 300;

#[derive(Serialize, sqlx::FromRow)]
pub struct SampleRow {
    pub id: String,
    pub sha256: String,
    pub width: i32,
    pub height: i32,
    pub tags: Vec<String>,
    pub filters: Vec<String>,
    pub person: Option<String>,
}

fn key(sha256: &str) -> String {
    format!("media/{sha256}.webp")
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

/// `GET /v1/samples`
pub async fn list(State(state): State<AppState>, headers: HeaderMap) -> Result<Response, ApiError> {
    let rows: Vec<SampleRow> = sqlx::query_as(
        "SELECT id, sha256, width, height, tags, filters, person FROM samples ORDER BY sort, id",
    )
    .fetch_all(&state.db)
    .await?;
    let body = json!({ "items": rows }).to_string();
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

/// `GET /v1/media/{sha256}.webp` — 이름이 해시 모양이 아니면 저장소를 보지도 않는다.
pub async fn file(
    State(state): State<AppState>,
    Path(file): Path<String>,
    headers: HeaderMap,
) -> Result<Response, ApiError> {
    let sha = file.strip_suffix(".webp").ok_or(ApiError::NotFound)?;
    if sha.len() != 64
        || !sha
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
    {
        return Err(ApiError::NotFound);
    }
    let etag = format!("\"{sha}\"");
    let head = [
        (header::ETAG, etag.clone()),
        (
            header::CACHE_CONTROL,
            "public, max-age=31536000, immutable".into(),
        ),
        (header::CONTENT_TYPE, "image/webp".into()),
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

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PutSample {
    /// WebP, base64.
    pub image: String,
    #[serde(default)]
    pub tags: Vec<String>,
    #[serde(default)]
    pub filters: Vec<String>,
    pub person: Option<String>,
    pub license: String,
    pub source_url: Option<String>,
    pub author: Option<String>,
    #[serde(default)]
    pub sort: i32,
}

fn slug(s: &str) -> bool {
    (1..=60).contains(&s.len())
        && s.bytes()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
}

/// WebP 크기. 촬영 위치 같은 정보(EXIF·XMP)가 든 파일은 None — 공개 사진에 섞여 나가지 않게.
pub fn webp_size(b: &[u8]) -> Option<(i32, i32)> {
    if ImageKind::sniff(b) != Some(ImageKind::Webp) || b.len() < 30 {
        return None;
    }
    let u24 = |i: usize| i32::from(b[i]) | i32::from(b[i + 1]) << 8 | i32::from(b[i + 2]) << 16;
    match &b[12..16] {
        b"VP8 " if b[23..26] == [0x9D, 0x01, 0x2A] => {
            let side = |i: usize| i32::from(u16::from_le_bytes([b[i], b[i + 1]]) & 0x3FFF);
            Some((side(26), side(28)))
        }
        b"VP8L" if b[20] == 0x2F => {
            let v = u32::from_le_bytes([b[21], b[22], b[23], b[24]]);
            Some(((v & 0x3FFF) as i32 + 1, (v >> 14 & 0x3FFF) as i32 + 1))
        }
        // 칸 표시: 0x08 = EXIF, 0x04 = XMP.
        b"VP8X" if b[20] & 0x0C == 0 => Some((u24(24) + 1, u24(27) + 1)),
        _ => None,
    }
}

/// `PUT /v1/admin/samples/{id}` — 새로 넣거나 통째로 바꾼다.
pub async fn admin_put(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(id): Path<String>,
    Json(body): Json<PutSample>,
) -> Result<impl IntoResponse, ApiError> {
    let known = matches!(body.license.as_str(), "cc0" | "own");
    let sourced = body.license == "own"
        || body
            .source_url
            .as_deref()
            .is_some_and(|u| u.starts_with("https://"));
    let names = body
        .tags
        .iter()
        .chain(&body.filters)
        .chain(&body.person)
        .all(|s| slug(s));
    if !slug(&id) || !known || !sourced || !names {
        return Err(ApiError::BadRequest("bad_sample"));
    }
    let bytes = STANDARD
        .decode(body.image.trim())
        .map_err(|_| ApiError::BadRequest("bad_sample"))?;
    if bytes.len() > MAX_BYTES {
        return Err(ApiError::TooLarge);
    }
    let (width, height) = webp_size(&bytes).ok_or(ApiError::UnsupportedMedia)?;
    if !(1..=2048).contains(&width) || !(1..=2048).contains(&height) {
        return Err(ApiError::BadRequest("bad_sample"));
    }
    let sha = hex::encode(Sha256::digest(&bytes));
    let old: Option<String> = sqlx::query_scalar("SELECT sha256 FROM samples WHERE id = $1")
        .bind(&id)
        .fetch_optional(&state.db)
        .await?;
    // 파일 먼저, 표는 나중 — 목록에 있는데 파일이 없는 순간이 없게.
    state.media.put(&key(&sha), &bytes).await?;
    sqlx::query(
        "INSERT INTO samples (id, sha256, width, height, tags, filters, person, license, source_url, author, sort) \
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11) \
         ON CONFLICT (id) DO UPDATE SET sha256 = EXCLUDED.sha256, width = EXCLUDED.width, \
         height = EXCLUDED.height, tags = EXCLUDED.tags, filters = EXCLUDED.filters, \
         person = EXCLUDED.person, license = EXCLUDED.license, source_url = EXCLUDED.source_url, \
         author = EXCLUDED.author, sort = EXCLUDED.sort, updated_at = now()",
    )
    .bind(&id)
    .bind(&sha)
    .bind(width)
    .bind(height)
    .bind(&body.tags)
    .bind(&body.filters)
    .bind(&body.person)
    .bind(&body.license)
    .bind(&body.source_url)
    .bind(&body.author)
    .bind(body.sort)
    .execute(&state.db)
    .await?;
    if let Some(old) = old
        && old != sha
    {
        drop_unused(&state, &old).await?;
    }
    Ok(Json(json!({ "sha256": sha })))
}

/// `DELETE /v1/admin/samples/{id}` — 없던 것이어도 204.
pub async fn admin_delete(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(id): Path<String>,
) -> Result<impl IntoResponse, ApiError> {
    let sha: Option<String> =
        sqlx::query_scalar("DELETE FROM samples WHERE id = $1 RETURNING sha256")
            .bind(&id)
            .fetch_optional(&state.db)
            .await?;
    if let Some(sha) = sha {
        drop_unused(&state, &sha).await?;
    }
    Ok(StatusCode::NO_CONTENT)
}

/// 다른 견본이 같은 파일을 쓰지 않으면 디스크에서도 지운다.
async fn drop_unused(state: &AppState, sha: &str) -> Result<(), ApiError> {
    let used: bool = sqlx::query_scalar("SELECT EXISTS (SELECT 1 FROM samples WHERE sha256 = $1)")
        .bind(sha)
        .fetch_one(&state.db)
        .await?;
    if !used {
        state.media.delete(&key(sha)).await?;
    }
    Ok(())
}
