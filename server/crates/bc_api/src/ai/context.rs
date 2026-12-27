//! 앞 대화 (텔레그램 소담 `memory.past_turns`·`recent_actions` 를 옮김).
//!
//! 소담은 앞 턴을 `assistant` 메시지로 다시 넣지 않는다. 앞에서 오간 말·한 일을 한 덩어리 '데이터'로 만들어
//! 이번 user 메시지 앞에 태그로 넣는다 (지어낸 '내 앞 답'으로 지시를 심지 못하게, 캐시 앞부분은 그대로).
//! - 앱은 같은 대화의 앞 작업 id 만 보낸다. 내용은 서버가 그 사람 작업에서 꺼낸다 (앱이 보낸 글을 믿지 않는다).
//! - 한 턴 = 사용자가 한 말 · 넣은 사진 수 · 소담이 그리라고 쓴 지시문(무엇을 바꿨나) · 소담 답 · 되물은 것 · 결과.
//! - 상한: 최근 [MAX_TURNS] 턴, [WINDOW_HOURS] 시간 안, 전체 [MAX_CHARS] 자 (넘으면 오래된 것부터 뺌).
//! - 방금 만든 그림을 이어 고치는 것(소담 `last_made_image`)은 앱이 한다: 결과가 입력창에 붙어서 image 1 로 온다.
//!   사용자가 그 사진을 ✕ 로 빼고 보냈으면 새로 그리라는 뜻이라 서버가 다시 붙이지 않는다.

use super::agent::{Turn, clip};
use chrono::{DateTime, Utc};
use sqlx::PgPool;
use uuid::Uuid;

pub const MAX_TURNS: usize = 6;
pub const WINDOW_HOURS: i64 = 12;
pub const MAX_CHARS: usize = 2500;
const USER_CHARS: usize = 300;
const DRAW_CHARS: usize = 300;
const REPLY_CHARS: usize = 400;

/// 이번 말에 붙일 것.
#[derive(Debug, Default)]
pub struct Context {
    /// 앞 턴들을 적은 글 (태그 안에 넣을 데이터). 없으면 빈 글.
    pub history: String,
    /// 앞에서 사용자가 한 말 (화풍을 말했는지 볼 때 같이 본다 — "애니풍으로" 다음 "더 밝게").
    pub said: String,
}

type Row = (
    Uuid,
    DateTime<Utc>,
    serde_json::Value,
    String,
    Option<i32>,
    Option<String>,
    Option<serde_json::Value>,
    bool,
);

/// 앱이 보낸 앞 작업 id → 그 사람 것만, 보관 시간이 안 지난 것만.
pub async fn load(
    db: &PgPool,
    user: Uuid,
    job: Uuid,
    ids: &[Uuid],
) -> Result<Context, sqlx::Error> {
    if ids.is_empty() {
        return Ok(Context::default());
    }
    let mut rows: Vec<Row> = sqlx::query_as(
        "SELECT id, created_at, payload, status, result_count, error, agent,
                (purged_at IS NOT NULL OR expires_at < now())
         FROM ai_jobs
         WHERE id = ANY($1) AND user_id = $2 AND kind = $3 AND id <> $4
           AND created_at > now() - make_interval(hours => $5)
         ORDER BY created_at DESC LIMIT $6",
    )
    .bind(ids)
    .bind(user)
    .bind(super::JOB_KIND)
    .bind(job)
    .bind(WINDOW_HOURS as i32)
    .bind(MAX_TURNS as i64)
    .fetch_all(db)
    .await?;
    rows.reverse();
    let now = Utc::now();
    let mut turns: Vec<String> = vec![];
    let mut said = vec![];
    for (_, at, payload, status, results, error, agent, gone) in &rows {
        let turn: Turn = agent
            .clone()
            .and_then(|a| serde_json::from_value(a).ok())
            .unwrap_or_default();
        let words = super::templates::clean(payload["prompt"].as_str().unwrap_or_default());
        if !words.is_empty() {
            said.push(words.clone());
        }
        turns.push(line(
            (now - *at).num_minutes(),
            &payload["template"],
            &words,
            payload["inputs"].as_array().map_or(0, Vec::len),
            &turn,
            status,
            results.unwrap_or(0),
            error.as_deref(),
            *gone,
        ));
    }
    fit(&mut turns);
    Ok(Context {
        history: turns.join("\n"),
        said: said.join("\n"),
    })
}

/// 전체 상한: 오래된 턴부터 뺀다 (가장 최근 턴은 늘 남긴다).
fn fit(turns: &mut Vec<String>) {
    while turns.len() > 1 && turns.iter().map(|t| t.chars().count()).sum::<usize>() > MAX_CHARS {
        turns.remove(0);
    }
}

/// 한 턴 한 덩어리 (영어 꼬리표 + 사용자가 쓴 글 그대로).
#[allow(clippy::too_many_arguments)]
fn line(
    minutes: i64,
    template: &serde_json::Value,
    words: &str,
    photos: usize,
    turn: &Turn,
    status: &str,
    results: i32,
    error: Option<&str>,
    gone: bool,
) -> String {
    let mut out = format!("- {} minutes ago, the user", minutes.max(0));
    let template = template.as_str().unwrap_or_default();
    if template != super::templates::agent_template() && !template.is_empty() {
        out.push_str(&format!(" used the template \"{template}\""));
    }
    if words.is_empty() {
        out.push_str(" sent");
    } else {
        out.push_str(&format!(" said \"{}\"", clip(words, USER_CHARS)));
    }
    out.push_str(&format!(" with {photos} photo(s)."));
    if let Some(d) = &turn.drawing {
        out.push_str(&format!(
            " You called make_image with: \"{}\".",
            clip(d, DRAW_CHARS)
        ));
    }
    let result = match (status, error) {
        ("done", _) if results > 0 && gone => format!(" Made {results} picture(s) (now deleted)."),
        ("done", _) if results > 0 => format!(" Made {results} picture(s)."),
        ("done", _) => String::new(),
        ("failed", Some("blocked")) => " The image model's safety system refused it.".into(),
        ("failed", Some(e)) if e.starts_with("canceled") => " The user stopped it.".into(),
        ("failed", _) => " It failed.".into(),
        _ => " Still running.".into(),
    };
    out.push_str(&result);
    if !turn.reply.trim().is_empty() {
        out.push_str(&format!(
            " You replied: \"{}\".",
            clip(turn.reply.trim(), REPLY_CHARS)
        ));
    }
    for a in &turn.ask {
        let choices: Vec<&str> = a.options.iter().map(|o| o.label.as_str()).collect();
        out.push_str(&format!(
            " You asked: \"{}\" ({}).",
            a.question,
            choices.join(" / ")
        ));
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn 길면_오래된_턴부터_빼고_마지막_턴은_남긴다() {
        let mut t = vec!["가".repeat(1500), "나".repeat(1500), "다".repeat(1000)];
        fit(&mut t);
        assert_eq!(t.len(), 2);
        assert!(t[0].starts_with('나'));
        let mut one = vec!["라".repeat(MAX_CHARS * 2)];
        fit(&mut one);
        assert_eq!(one.len(), 1);
    }

    #[test]
    fn 한_턴을_한_줄로_적는다() {
        let turn = Turn {
            drawing: Some("Lower the bangs in image 1.".into()),
            reply: "앞머리를 내렸어요.".into(),
            ..Turn::default()
        };
        let l = line(
            12,
            &json!(super::super::templates::agent_template()),
            "앞머리 내려 줘",
            1,
            &turn,
            "done",
            1,
            None,
            false,
        );
        assert_eq!(
            l,
            "- 12 minutes ago, the user said \"앞머리 내려 줘\" with 1 photo(s). \
             You called make_image with: \"Lower the bangs in image 1.\". Made 1 picture(s). \
             You replied: \"앞머리를 내렸어요.\"."
        );
        let t = line(
            3,
            &json!("studio_profile"),
            "",
            2,
            &Turn::default(),
            "failed",
            0,
            Some("blocked"),
            false,
        );
        assert!(t.contains("used the template \"studio_profile\" sent with 2 photo(s)."));
        assert!(t.contains("safety system refused"));
    }
}
