//! AI 템플릿 HTTP (openapi.yaml 의 /v1/devices, /v1/ai/…). /v1/me 는 account.rs.

use crate::{
    AppState,
    ai::{
        AiService, JobView, NewJob,
        reports::{self, AdminAuth, NewReport},
    },
    auth::{self, AuthUser},
    credits,
    error::ApiError,
    limits::{self, Limits},
};
use axum::{
    Extension, Json,
    extract::{Multipart, Path, Query, State},
    http::{HeaderMap, StatusCode, header},
    response::IntoResponse,
};
use serde::Deserialize;
use serde_json::json;
use std::{sync::Arc, time::Duration};
use uuid::Uuid;

fn ai(state: &AppState) -> Result<&Arc<AiService>, ApiError> {
    state.ai.as_ref().ok_or(ApiError::AiUnavailable)
}

#[derive(Deserialize, Default)]
pub struct NewDevice {
    pub birth_year: Option<i32>,
    /// 'ios'·'android'. 기기 목록에 종류만 보여 준다 (이름·모델은 안 받는다).
    pub platform: Option<String>,
}

/// 앱을 처음 켰을 때 한 번. 토큰 원문은 이 응답에만 나온다.
pub async fn create_device(
    State(state): State<AppState>,
    Extension(limits): Extension<Arc<Limits>>,
    headers: HeaderMap,
    body: Option<Json<NewDevice>>,
) -> Result<impl IntoResponse, ApiError> {
    if limits::address(&headers).is_some_and(|ip| !limits.devices.take(&ip, 1)) {
        return Err(ApiError::TooManyAttempts);
    }
    let NewDevice {
        birth_year,
        platform,
    } = body.map(|b| b.0).unwrap_or_default();
    let birth_year = birth_year.filter(|y| (1900..=2100).contains(y));
    let platform = platform.filter(|p| matches!(p.as_str(), "ios" | "android"));
    let token = auth::new_token()?;
    let mut tx = state.db.begin().await?;
    let user: Uuid = sqlx::query_scalar("INSERT INTO users (birth_year) VALUES ($1) RETURNING id")
        .bind(birth_year)
        .fetch_one(&mut *tx)
        .await?;
    sqlx::query("INSERT INTO devices (token_hash, user_id, platform) VALUES ($1, $2, $3)")
        .bind(auth::hash(&token))
        .bind(user)
        .bind(platform)
        .execute(&mut *tx)
        .await?;
    tx.commit().await?;
    if state.free_credits > 0 {
        credits::grant(
            &state.db,
            user,
            state.free_credits,
            "welcome",
            None,
            &format!("welcome:{user}"),
        )
        .await?;
    }
    let balance = credits::balance(&state.db, user).await?;
    Ok((
        StatusCode::CREATED,
        Json(json!({ "token": token, "user_id": user, "credits": balance })),
    ))
}

/// 사진을 이 시간 안에 다 받아야 한다. 앱은 15MB 에 5분까지 기다리고(초당 50KB) 그 뒤엔 스스로 끊는다.
const UPLOAD_TIME: Duration = Duration::from_secs(360);

/// multipart: template, variants, prompt?, consent_other?, answer? (소담 카드에 답한 말), client_key?, image (1~2개, 순서대로), mask? (지우기)
/// 사진은 메모리에 통째로 받으므로 한 번에 몇 명만, 시간 안에. 자리가 없으면 503 ai_busy.
pub async fn create_job(
    State(state): State<AppState>,
    Extension(limits): Extension<Arc<Limits>>,
    AuthUser(user): AuthUser,
    form: Multipart,
) -> Result<impl IntoResponse, ApiError> {
    let svc = ai(&state)?;
    svc.may_send(user).await?;
    let id = {
        let _seat = limits.upload().await?;
        let req = tokio::time::timeout(UPLOAD_TIME, read_job(form))
            .await
            .map_err(|_| ApiError::BadRequest("bad_request"))??;
        svc.create(user, req).await?
    };
    let view = svc.view(user, id).await?;
    Ok((StatusCode::ACCEPTED, Json(view)))
}

async fn read_job(mut form: Multipart) -> Result<NewJob, ApiError> {
    let mut req = NewJob {
        template: String::new(),
        variants: 1,
        prompt: None,
        consent_other: false,
        answer: false,
        context: Vec::new(),
        memory: Vec::new(),
        client_key: None,
        images: Vec::new(),
        mask: None,
    };
    while let Some(field) = form
        .next_field()
        .await
        .map_err(|_| ApiError::BadRequest("bad_request"))?
    {
        let name = field.name().unwrap_or_default().to_string();
        match name.as_str() {
            "image" => {
                if req.images.len() >= 4 {
                    return Err(ApiError::BadRequest("too_many_images"));
                }
                let bytes = field.bytes().await.map_err(|_| ApiError::TooLarge)?;
                req.images.push(bytes.to_vec());
            }
            "mask" => {
                if req.mask.is_some() {
                    return Err(ApiError::BadRequest("bad_mask"));
                }
                let bytes = field.bytes().await.map_err(|_| ApiError::TooLarge)?;
                req.mask = Some(bytes.to_vec());
            }
            "template" | "variants" | "prompt" | "consent_other" | "answer" | "context"
            | "memory" | "client_key" => {
                let text = field
                    .text()
                    .await
                    .map_err(|_| ApiError::BadRequest("bad_request"))?;
                if text.len() > 2000 {
                    return Err(ApiError::BadRequest("bad_request"));
                }
                match name.as_str() {
                    "template" => req.template = text,
                    "variants" => {
                        req.variants = text
                            .trim()
                            .parse()
                            .map_err(|_| ApiError::BadRequest("bad_variants"))?
                    }
                    "prompt" => req.prompt = Some(text),
                    "consent_other" => req.consent_other = text.trim() == "true",
                    "answer" => req.answer = text.trim() == "true",
                    // 폰에 있는 취향 기억 (줄마다). 앱을 믿지 않고 다시 다듬는다.
                    "memory" => req.memory = super::memory::incoming(&text),
                    // 쉼표로 이은 앞 작업 id. 틀린 것은 버리고 최근 것만.
                    "context" => {
                        let ids: Vec<Uuid> = text
                            .split(',')
                            .filter_map(|s| s.trim().parse().ok())
                            .collect();
                        let skip = ids.len().saturating_sub(super::context::MAX_TURNS);
                        req.context = ids.into_iter().skip(skip).collect();
                    }
                    _ => req.client_key = Some(text),
                }
            }
            _ => return Err(ApiError::BadRequest("bad_request")),
        }
    }
    Ok(req)
}

pub async fn job(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
    Path(id): Path<Uuid>,
) -> Result<Json<JobView>, ApiError> {
    Ok(Json(ai(&state)?.view(user, id).await?))
}

/// 말로 효과 만들기 (JSON: words, now?, pro?, wears_glasses?). 바로 답한다 — 크레딧은 안 쓰고 하루 횟수만 센다.
pub async fn effect(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
    Json(body): Json<super::words::Ask>,
) -> Result<Json<super::words::Answer>, ApiError> {
    Ok(Json(ai(&state)?.effect(user, body).await?))
}

/// 만들기 멈추기. 돌려받았는지는 응답의 refunded.
pub async fn cancel(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
    Path(id): Path<Uuid>,
) -> Result<Json<JobView>, ApiError> {
    Ok(Json(ai(&state)?.cancel(user, id).await?))
}

pub async fn result(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
    Path((id, n)): Path<(Uuid, u32)>,
) -> Result<impl IntoResponse, ApiError> {
    let bytes = ai(&state)?.result(user, id, n).await?;
    Ok((
        [
            (header::CONTENT_TYPE, "image/png"),
            (header::CACHE_CONTROL, "private, max-age=86400"),
        ],
        bytes,
    ))
}

/// 결과 한 장 신고 (JSON: reason, note?). 앱을 나가지 않고 신고 (ADR 0022).
pub async fn report(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
    Path((id, n)): Path<(Uuid, u32)>,
    Json(body): Json<NewReport>,
) -> Result<impl IntoResponse, ApiError> {
    let report = ai(&state)?.report(user, id, n, body).await?;
    Ok((StatusCode::CREATED, Json(json!({ "id": report }))))
}

/// 템플릿별 인기 수와 잠시 멈춘 템플릿 (출입증 없이, 10분 캐시). AI 를 끈 서버는 503 ai_unavailable.
pub async fn popular(State(state): State<AppState>) -> Result<impl IntoResponse, ApiError> {
    ai(&state)?;
    let counts = super::popular::counts(&state.db).await?;
    let paused = reports::paused(&state.db).await?;
    Ok((
        [(header::CACHE_CONTROL, "public, max-age=600")],
        Json(
            json!({ "window_days": super::popular::WINDOW_DAYS, "counts": counts, "paused": paused }),
        ),
    ))
}

/// 내 신고 내역 (새것부터 100줄).
pub async fn my_reports(
    State(state): State<AppState>,
    AuthUser(user): AuthUser,
) -> Result<impl IntoResponse, ApiError> {
    ai(&state)?;
    let items = reports::mine(&state.db, user).await?;
    Ok(Json(json!({ "items": items })))
}

#[derive(Deserialize)]
pub struct ReportQuery {
    pub status: Option<String>,
}

/// 운영자: 신고 목록 + 템플릿별 열린 신고 수.
pub async fn admin_reports(
    State(state): State<AppState>,
    _: AdminAuth,
    Query(q): Query<ReportQuery>,
) -> Result<impl IntoResponse, ApiError> {
    let status = q.status.as_deref().unwrap_or("open");
    let items = reports::list(&state.db, status).await?;
    let by_template: Vec<_> = reports::open_by_template(&state.db)
        .await?
        .into_iter()
        .map(|(template, open)| json!({ "template": template, "open": open }))
        .collect();
    let paused = reports::paused(&state.db).await?;
    Ok(Json(
        json!({ "items": items, "by_template": by_template, "paused": paused }),
    ))
}

/// 날·모델·쓰임새·입력·캐시 읽기·캐시 쓰기·출력·횟수·마이크로달러.
type UsageRow = (
    chrono::NaiveDate,
    String,
    String,
    i64,
    i64,
    i64,
    i64,
    i32,
    i64,
);

#[derive(Deserialize)]
pub struct UsageQuery {
    pub days: Option<i32>,
}

/// 운영자: AI 요금 (소담 `.사용량`·tools/usage_report.py). 날·모델·쓰임새마다 토큰·캐시 적중·요금, 오늘 쓴 것과 상한.
pub async fn admin_usage(
    State(state): State<AppState>,
    _: AdminAuth,
    Query(q): Query<UsageQuery>,
) -> Result<impl IntoResponse, ApiError> {
    let days = q.days.unwrap_or(7).clamp(1, 90);
    let rows: Vec<UsageRow> = sqlx::query_as(
        "SELECT day, model, purpose, input, cached, written, output, calls, micro FROM ai_usage
             WHERE day > $1 - $2 ORDER BY day DESC, micro DESC",
    )
    .bind(super::usage::today())
    .bind(days)
    .fetch_all(&state.db)
    .await?;
    let items: Vec<_> = rows
        .into_iter()
        .map(|(day, model, purpose, input, cached, written, output, calls, micro)| {
            json!({ "day": day, "model": model, "purpose": purpose, "input": input, "cached": cached,
                "written": written, "output": output, "calls": calls, "usd": micro as f64 / super::usage::MICRO,
                // 캐시에서 읽은 입력 비율 (소담 실측 agent 65~79%)
                "cache_rate": if input > 0 { cached as f64 / input as f64 } else { 0.0 } })
        })
        .collect();
    let c = super::usage::costs();
    let (today, _) = super::usage::spent(&state.db, None).await?;
    Ok(Json(json!({
        "items": items,
        "today_usd": today as f64 / super::usage::MICRO,
        "daily_usd": c.daily_usd,
        "user_daily_usd": c.user_daily_usd,
    })))
}

#[derive(Deserialize)]
pub struct ReportStatus {
    pub status: String,
}

/// 운영자: 신고 처리 (reviewed | actioned | dismissed).
pub async fn admin_report_status(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(id): Path<Uuid>,
    Json(body): Json<ReportStatus>,
) -> Result<impl IntoResponse, ApiError> {
    reports::set_status(&state.db, id, &body.status).await?;
    Ok(StatusCode::NO_CONTENT)
}

/// 운영자: 한 템플릿의 열린 신고를 한 번에 처리 (멈춘 템플릿을 살펴보고 다시 열 때).
pub async fn admin_template_reports(
    State(state): State<AppState>,
    _: AdminAuth,
    Path(template): Path<String>,
    Json(body): Json<ReportStatus>,
) -> Result<impl IntoResponse, ApiError> {
    let n = reports::set_template_status(&state.db, &template, &body.status).await?;
    Ok(Json(json!({ "changed": n })))
}
