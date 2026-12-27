//! AI 요금 세기 (텔레그램 소담 `llm._record`·`costs.py`·`agentlog` 실행 누적을 옮김).
//!
//! - OpenAI 답을 읽는 곳(openai.rs)이 답에 든 토큰 수를 [record] 한다. 지금 도는 일(작업 하나·말로 효과 한 번)에
//!   [Meter] 가 걸려 있으면 거기에 쌓인다 (tokio task_local — 소담의 ContextVar `agentlog.current`).
//! - 일이 끝나면 [Meter::save] 가 하루 표(`ai_usage`)와 그 작업(`ai_jobs.cost_micro`)에 한 트랜잭션으로 적는다.
//! - 요금표·하루 상한의 원본은 ssot/ai_templates.yaml `costs` (templates.g.json 으로 들어온다).
//! - 요금표에 없는 모델은 표의 가장 비싼 값으로 센다 (적게 세지 않게, 소담 usd_micro 와 같음).

use chrono::{NaiveDate, Utc};
use serde::Deserialize;
use serde_json::Value;
use sqlx::PgPool;
use std::{
    collections::HashMap,
    future::Future,
    sync::{Arc, Mutex},
};
use uuid::Uuid;

/// $1 = 1_000_000 마이크로달러.
pub const MICRO: f64 = 1_000_000.0;
/// 이미지 모델 이름 앞머리 (요금표에 없는 이미지 모델 = 아는 이미지 요금 중 가장 비싼 값).
const IMAGE_PREFIX: &str = "gpt-image";

#[derive(Debug, Deserialize)]
pub struct Costs {
    pub cache_write_mult: f64,
    pub daily_usd: f64,
    pub user_daily_usd: f64,
    /// 모델 → [입력, 캐시 입력, 출력] $ / 1M 토큰.
    pub prices: HashMap<String, [f64; 3]>,
}

/// 한 번 부른 것의 토큰 수. input 은 cached·written 을 포함한다 (OpenAI usage 모양).
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub struct Tokens {
    pub input: i64,
    pub cached: i64,
    pub written: i64,
    pub output: i64,
}

impl Tokens {
    /// Responses API·이미지 API 의 `usage` (같은 이름을 쓴다). 없으면 None.
    /// 출력이 안 적혀 있으면 total − input (소담 `out = total - prompt`).
    pub fn read(usage: &Value) -> Option<Self> {
        let n = |v: &Value| v.as_i64().unwrap_or(0).max(0);
        if !usage.is_object() {
            return None;
        }
        let input = n(&usage["input_tokens"]);
        let d = &usage["input_tokens_details"];
        let output = if usage["output_tokens"].is_number() {
            n(&usage["output_tokens"])
        } else {
            (n(&usage["total_tokens"]) - input).max(0)
        };
        let cached = n(&d["cached_tokens"]).min(input);
        let written = n(&d["cache_write_tokens"]).min(input - cached);
        let t = Self {
            input,
            cached,
            written,
            output,
        };
        (t != Self::default()).then_some(t)
    }
}

impl Costs {
    fn price(&self, model: &str) -> [f64; 3] {
        if let Some(p) = self.prices.get(model) {
            return *p;
        }
        // 모르는 모델: 같은 갈래(이미지/글) 가운데 가장 비싼 값. 그 갈래가 표에 없으면 표 전체에서.
        let image = model.starts_with(IMAGE_PREFIX);
        let pick = |same: bool| {
            self.prices
                .iter()
                .filter(|(m, _)| !same || m.starts_with(IMAGE_PREFIX) == image)
                .map(|(_, p)| *p)
                .reduce(|a, b| [a[0].max(b[0]), a[1].max(b[1]), a[2].max(b[2])])
        };
        pick(true).or_else(|| pick(false)).unwrap_or([0.0; 3])
    }

    /// 마이크로달러 (올림). 캐시에 새로 쓴 입력은 입력값 × cache_write_mult (소담 token_cost).
    pub fn micro(&self, model: &str, t: Tokens) -> i64 {
        let [inp, cached, out] = self.price(model);
        let plain = (t.input - t.cached - t.written).max(0) as f64;
        let usd_micro = plain * inp
            + t.written as f64 * inp * self.cache_write_mult
            + t.cached as f64 * cached
            + t.output as f64 * out;
        // round: 부동소수 오차로 1 더 올리지 않게 (소담 usd_micro).
        ((usd_micro * 1e6).round() / 1e6).ceil() as i64
    }

    pub fn daily_micro(&self) -> i64 {
        (self.daily_usd * MICRO) as i64
    }

    pub fn user_daily_micro(&self) -> i64 {
        (self.user_daily_usd * MICRO) as i64
    }
}

pub fn costs() -> &'static Costs {
    &super::templates::catalog().costs
}

/// 한국 날짜 (하루 상한·하루 표의 날).
pub fn today() -> NaiveDate {
    (Utc::now() + chrono::Duration::hours(9)).date_naive()
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Line {
    pub model: String,
    pub purpose: &'static str,
    pub tokens: Tokens,
    pub micro: i64,
}

/// 일 하나(작업·말로 효과 한 번)에 든 요금 모음.
#[derive(Debug, Default)]
pub struct Meter {
    lines: Mutex<Vec<Line>>,
}

tokio::task_local! {
    static METER: Arc<Meter>;
    static PURPOSE: &'static str;
}

impl Meter {
    pub fn lines(&self) -> Vec<Line> {
        self.lines.lock().unwrap().clone()
    }

    pub fn total_micro(&self) -> i64 {
        self.lines.lock().unwrap().iter().map(|l| l.micro).sum()
    }

    /// 하루 표 + (작업이면) 그 작업의 요금. 한 트랜잭션으로 (하루 표만 늘고 작업은 0 인 일 없게).
    pub async fn save(&self, db: &PgPool, job: Option<Uuid>) -> Result<(), sqlx::Error> {
        let lines = std::mem::take(&mut *self.lines.lock().unwrap());
        if lines.is_empty() {
            return Ok(());
        }
        let day = today();
        let mut tx = db.begin().await?;
        let mut total = 0;
        for l in &lines {
            total += l.micro;
            sqlx::query(
                "INSERT INTO ai_usage (day, model, purpose, input, cached, written, output, calls, micro)
                 VALUES ($1, $2, $3, $4, $5, $6, $7, 1, $8)
                 ON CONFLICT (day, model, purpose) DO UPDATE SET
                   input = ai_usage.input + EXCLUDED.input, cached = ai_usage.cached + EXCLUDED.cached,
                   written = ai_usage.written + EXCLUDED.written, output = ai_usage.output + EXCLUDED.output,
                   calls = ai_usage.calls + 1, micro = ai_usage.micro + EXCLUDED.micro",
            )
            .bind(day)
            .bind(&l.model)
            .bind(l.purpose)
            .bind(l.tokens.input)
            .bind(l.tokens.cached)
            .bind(l.tokens.written)
            .bind(l.tokens.output)
            .bind(l.micro)
            .execute(&mut *tx)
            .await?;
        }
        if let Some(id) = job {
            sqlx::query("UPDATE ai_jobs SET cost_micro = cost_micro + $2 WHERE id = $1")
                .bind(id)
                .bind(total)
                .execute(&mut *tx)
                .await?;
        }
        tx.commit().await
    }
}

/// `fut` 안에서 부른 AI 요금을 `meter` 에 쌓는다.
pub async fn metered<F: Future>(meter: Arc<Meter>, fut: F) -> F::Output {
    METER.scope(meter, fut).await
}

/// `fut` 안에서 부른 것에 쓰임새 이름을 붙인다 (agent·helper·image·template·effect). 같은 일 안에서 겹쳐 돌아도 따로.
pub async fn purpose<F: Future>(name: &'static str, fut: F) -> F::Output {
    PURPOSE.scope(name, fut).await
}

/// 답에 든 `usage` 를 지금 일의 Meter 에 더한다. Meter 가 없으면(시험·도구) 아무것도 안 한다.
pub fn record(model: &str, usage: &Value) {
    let Some(tokens) = Tokens::read(usage) else {
        return;
    };
    let Ok(meter) = METER.try_with(Arc::clone) else {
        return;
    };
    let purpose = PURPOSE.try_with(|p| *p).unwrap_or("misc");
    let micro = costs().micro(model, tokens);
    meter.lines.lock().unwrap().push(Line {
        model: model.to_string(),
        purpose,
        tokens,
        micro,
    });
}

/// 오늘 서버 전체가 쓴 것 · 이 사람이 24시간 안 작업에 쓴 것 (마이크로달러).
pub async fn spent(db: &PgPool, user: Option<Uuid>) -> Result<(i64, i64), sqlx::Error> {
    let all: i64 =
        sqlx::query_scalar("SELECT COALESCE(SUM(micro), 0)::bigint FROM ai_usage WHERE day = $1")
            .bind(today())
            .fetch_one(db)
            .await?;
    let mine: i64 = match user {
        Some(u) => {
            sqlx::query_scalar(
                "SELECT COALESCE(SUM(cost_micro), 0)::bigint FROM ai_jobs
                 WHERE user_id = $1 AND created_at > now() - interval '24 hours'",
            )
            .bind(u)
            .fetch_one(db)
            .await?
        }
        None => 0,
    };
    Ok((all, mine))
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn costs() -> Costs {
        Costs {
            cache_write_mult: 1.25,
            daily_usd: 10.0,
            user_daily_usd: 1.0,
            prices: HashMap::from([
                ("luna".to_string(), [0.10, 0.01, 0.50]),
                ("gpt-image-x".to_string(), [8.0, 2.0, 30.0]),
            ]),
        }
    }

    /// 캐시 읽기는 싸게, 캐시 쓰기는 1.25배, 생각을 포함한 출력은 출력값으로 (소담 token_cost 와 같은 셈).
    #[test]
    fn 토큰을_모델_요금으로_마이크로달러로_바꾼다() {
        let c = costs();
        let t = Tokens {
            input: 10_000,
            cached: 6_000,
            written: 2_000,
            output: 1_000,
        };
        // (2000×0.10) + (2000×0.10×1.25) + (6000×0.01) + (1000×0.50) = 200+250+60+500
        assert_eq!(c.micro("luna", t), 1010);
        // 그림 한 장: 출력 1,056 토큰 × $30/1M ≈ $0.032 (소담 문서의 예).
        let pic = Tokens {
            input: 300,
            output: 1056,
            ..Tokens::default()
        };
        assert_eq!(c.micro("gpt-image-x", pic), 300 * 8 + 1056 * 30);
    }

    /// 표에 없는 모델은 적게 세지 않게 같은 갈래의 가장 비싼 값.
    #[test]
    fn 모르는_모델은_가장_비싼_값으로_센다() {
        let c = costs();
        let t = Tokens {
            input: 1000,
            output: 1000,
            ..Tokens::default()
        };
        assert_eq!(c.micro("gpt-image-new", t), c.micro("gpt-image-x", t));
        assert_eq!(c.micro("someone-else", t), c.micro("luna", t));
    }

    /// OpenAI usage 모양 읽기: 캐시 읽기·쓰기는 input 안, 출력이 없으면 total − input.
    #[test]
    fn usage_를_읽는다() {
        let t = Tokens::read(&json!({
            "input_tokens": 5000, "output_tokens": 300,
            "input_tokens_details": { "cached_tokens": 4000, "cache_write_tokens": 900 },
        }))
        .unwrap();
        assert_eq!(
            t,
            Tokens {
                input: 5000,
                cached: 4000,
                written: 900,
                output: 300
            }
        );
        let img = Tokens::read(&json!({ "input_tokens": 50, "total_tokens": 1100 })).unwrap();
        assert_eq!(img.output, 1050);
        assert!(Tokens::read(&Value::Null).is_none());
        let odd = Tokens::read(&json!({ "input_tokens": 10, "output_tokens": 1,
            "input_tokens_details": { "cached_tokens": 99, "cache_write_tokens": 99 } }))
        .unwrap();
        assert_eq!((odd.cached, odd.written), (10, 0), "input 을 넘지 않는다");
    }

    /// 걸린 Meter 에만 쌓이고, 쓰임새 이름은 겹쳐 돌아도 저마다 붙는다.
    #[tokio::test]
    async fn 지금_일의_meter_에만_쌓는다() {
        record("gpt-6-luna", &json!({ "input_tokens": 1 }));
        let m = Arc::new(Meter::default());
        metered(m.clone(), async {
            let a = purpose("agent", async {
                tokio::task::yield_now().await;
                record(
                    "gpt-6-luna",
                    &json!({ "input_tokens": 1000, "output_tokens": 10 }),
                );
            });
            let b = purpose("helper", async {
                record(
                    "gpt-6-luna",
                    &json!({ "input_tokens": 100, "output_tokens": 10 }),
                );
            });
            tokio::join!(a, b);
        })
        .await;
        let lines = m.lines();
        assert_eq!(lines.len(), 2, "Meter 밖에서 부른 것은 안 쌓인다");
        let mut purposes: Vec<_> = lines.iter().map(|l| l.purpose).collect();
        purposes.sort_unstable();
        assert_eq!(purposes, ["agent", "helper"]);
        assert!(m.total_micro() > 0);
    }
}
