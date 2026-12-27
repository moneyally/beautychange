//! 프롬프트 캐시 (텔레그램 소담 `llm._cache`·`with_breakpoint`·`_mark` 를 옮김).
//! 문서: https://developers.openai.com/api/docs/guides/prompt-caching
//!
//! - 늘 같은 앞부분(도구 목록 + 고정 규칙)을 쓰는 요청끼리 같은 `prompt_cache_key` 로 묶는다.
//! - GPT-6 은 캐시 쓰기 지점을 직접 찍는다 (`prompt_cache_options.mode = explicit` + 글 조각의
//!   `prompt_cache_breakpoint`). 보관은 '마지막으로 쓴 뒤 30분', 쓰기는 입력값의 1.25배, 읽기는 0.1배.
//!   자동(implicit)으로 두면 요청 끝까지 매번 1.25배로 써서 손해라 소담도 직접 찍는다.
//!   ① 맨 앞 system(고정 규칙) 끝 → 모든 사람이 캐시 하나를 같이 쓴다.
//!   ② (tail) 첫 user(이번 말·사진) 끝 → 같은 한 마디의 다음 라운드(그린 뒤 답)가 사진까지 다시 쓴다.
//!   사진도 캐시된다. 지점은 마지막 글 조각에 찍으므로 user 칸은 사진을 먼저, 글을 맨 끝에 둔다.
//! - 그 밖 모델(대체 모델 gpt-5.4 계열)은 `prompt_cache_retention: 24h` (소담 cfg.cache_retention 기본).
//! - API 가 캐시 칸을 거절하면 이 프로세스에선 끄고(자동 캐시) 다시 보낸다 (`cache_opts_off`).
//! - 1024 토큰 안 되는 앞부분은 원래 캐시가 안 된다 (작은 모델 한 줄 짓기 같은 것 — 키만 붙인다).

use serde_json::{Value, json};
use std::sync::atomic::{AtomicBool, Ordering};

static OFF: AtomicBool = AtomicBool::new(false);

/// 지점을 직접 찍는 모델 (소담 RESPONSES_PREFIXES).
pub fn explicit(model: &str) -> bool {
    model.starts_with("gpt-6") && !OFF.load(Ordering::Relaxed)
}

/// 캐시 칸 때문에 거절된 오류인가 (소담 _cache_rejected).
pub fn rejected(message: &str) -> bool {
    let m = message.to_lowercase();
    m.contains("prompt_cache") || m.contains("cache_breakpoint")
}

/// 거절됐으면 끄고 true (다시 보낼지). 이미 꺼져 있으면 false.
pub fn turn_off(message: &str) -> bool {
    if rejected(message) && !OFF.swap(true, Ordering::Relaxed) {
        tracing::warn!(error = %message, "캐시 지점 거절 → 자동 캐시로 (재시작 전까지)");
        return true;
    }
    false
}

/// 이 항목 끝(마지막 글 조각)에 쓰기 지점. 글이 하나도 없으면 그대로.
fn mark(item: &mut Value) {
    if let Some(s) = item["content"].as_str() {
        item["content"] = json!([{ "type": "input_text", "text": s }]);
    }
    if let Some(last) = item["content"]
        .as_array_mut()
        .and_then(|parts| parts.iter_mut().rev().find(|p| p["type"] == "input_text"))
    {
        last["prompt_cache_breakpoint"] = json!({ "mode": "explicit" });
    }
}

/// 요청 본문에 캐시 칸을 붙인다. `tail`: 맨 앞 system 묶음 다음 첫 user 끝에도 지점 (여러 라운드 도는 소담만).
pub fn apply(body: &mut Value, key: &str, tail: bool) {
    body["prompt_cache_key"] = json!(key);
    let model = body["model"].as_str().unwrap_or_default().to_string();
    if !explicit(&model) {
        if !model.starts_with("gpt-6") {
            body["prompt_cache_retention"] = json!("24h");
        }
        return;
    }
    body["prompt_cache_options"] = json!({ "mode": "explicit" });
    let Some(input) = body["input"].as_array_mut() else {
        return;
    };
    if input.first().is_none_or(|i| i["role"] != "system") {
        return;
    }
    let mut last = 0;
    while input.get(last + 1).is_some_and(|i| i["role"] == "system") {
        last += 1;
    }
    let mut marks = vec![0];
    if last > 0 {
        marks.push(last);
    }
    if tail && input.get(last + 1).is_some_and(|i| i["role"] == "user") {
        marks.push(last + 1);
    }
    for i in marks {
        mark(&mut input[i]);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn points(v: &Value) -> usize {
        v.to_string().matches("prompt_cache_breakpoint").count()
    }

    /// GPT-6: 고정 규칙 끝 + (tail) 이번 말 끝, 사진 뒤 글 조각에. 다른 모델은 보관 시간만.
    #[test]
    fn 고정_규칙_끝과_이번_말_끝에_지점을_찍는다() {
        let input = json!([
            { "role": "system", "content": "RULES" },
            { "role": "user", "content": [
                { "type": "input_image", "image_url": "data:," },
                { "type": "input_text", "text": "말" },
            ] },
            { "type": "function_call_output", "call_id": "c", "output": "x" },
        ]);
        let mut b = json!({ "model": "gpt-6-luna", "input": input });
        apply(&mut b, "bc:agent", true);
        assert_eq!(b["prompt_cache_key"], "bc:agent");
        assert_eq!(b["prompt_cache_options"]["mode"], "explicit");
        assert_eq!(
            b["input"][0]["content"][0]["prompt_cache_breakpoint"]["mode"],
            "explicit"
        );
        assert_eq!(b["input"][0]["content"][0]["text"], "RULES");
        assert!(
            b["input"][1]["content"][0]
                .get("prompt_cache_breakpoint")
                .is_none()
        );
        assert_eq!(
            b["input"][1]["content"][1]["prompt_cache_breakpoint"]["mode"],
            "explicit"
        );
        assert_eq!(points(&b), 2, "최대 4개 안");

        let mut once = json!({ "model": "gpt-6-luna", "input": input });
        apply(&mut once, "k", false);
        assert_eq!(points(&once), 1, "한 번에 끝나는 요청은 고정 규칙만");

        let mut old = json!({ "model": "gpt-5.4-mini", "input": input });
        apply(&mut old, "k", true);
        assert_eq!(points(&old), 0);
        assert_eq!(old["prompt_cache_retention"], "24h");
        assert!(old.get("prompt_cache_options").is_none());
    }

    /// 캐시 칸 때문에 거절된 것만 알아본다 (그림 크기 같은 다른 오류로 캐시를 끄지 않게).
    /// 끄기(turn_off) 자체는 전역 상태라 시험에서 바꾸지 않는다 — 함께 도는 다른 시험이 흔들린다.
    #[test]
    fn 캐시_칸_거절만_알아본다() {
        assert!(!rejected("400 invalid_value image too big"));
        assert!(rejected("400 Unknown parameter: 'prompt_cache_options'"));
        assert!(rejected(
            "400 input[0].content[0].prompt_cache_breakpoint is not supported"
        ));
    }
}
