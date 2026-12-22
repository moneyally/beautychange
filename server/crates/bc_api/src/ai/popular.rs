//! 템플릿 인기 수 (템플릿 탭 '인기' 칩). 최근 [WINDOW_DAYS]일 동안 끝까지 만든(done) AI 작업 수를 템플릿별로만 센다 —
//! 누가 썼는지는 내보내지 않는다. 전체가 [MIN_TOTAL] 개 미만이면 빈 목록 (몇 명의 사용으로 '인기'를 정하지 않게).

use sqlx::PgPool;
use std::collections::BTreeMap;

pub const WINDOW_DAYS: i32 = 14;
pub const MIN_TOTAL: i64 = 30;

pub async fn counts(db: &PgPool) -> sqlx::Result<BTreeMap<String, i64>> {
    let rows: Vec<(String, i64)> = sqlx::query_as(
        "SELECT payload->>'template', count(*) FROM ai_jobs \
         WHERE status = 'done' AND created_at > now() - make_interval(days => $1) \
           AND payload ? 'template' \
         GROUP BY 1",
    )
    .bind(WINDOW_DAYS)
    .fetch_all(db)
    .await?;
    let total: i64 = rows.iter().map(|(_, n)| n).sum();
    if total < MIN_TOTAL {
        return Ok(BTreeMap::new());
    }
    Ok(rows.into_iter().collect())
}
