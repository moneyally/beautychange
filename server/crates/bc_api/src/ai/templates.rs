//! 템플릿 목록. 원본은 ssot/ai_templates.yaml, 이 파일은 bc_tool 이 만든 templates.g.json 을 읽기만 한다.

use serde::Deserialize;
use std::{collections::HashMap, sync::OnceLock};

#[derive(Debug, Deserialize)]
pub struct Catalog {
    pub model: String,
    pub quality: String,
    pub prompt_max_chars: usize,
    pub max_variants: u32,
    pub max_input_bytes: usize,
    pub templates: HashMap<String, Template>,
}

#[derive(Debug, Deserialize)]
pub struct Template {
    pub inputs: usize,
    pub other_person: Vec<bool>,
    pub credits: i64,
    pub size: String,
    pub custom_prompt: bool,
    pub minor_hidden: bool,
    pub prompt: String,
}

impl Template {
    pub fn needs_other_consent(&self) -> bool {
        self.other_person.iter().any(|b| *b)
    }
}

/// 빌드에 묶인 목록. JSON 이 깨졌으면 시작할 때 바로 죽는다 (시험이 먼저 잡는다).
pub fn catalog() -> &'static Catalog {
    static C: OnceLock<Catalog> = OnceLock::new();
    C.get_or_init(|| {
        serde_json::from_str(include_str!("templates.g.json"))
            .expect("templates.g.json 이 깨졌어요")
    })
}

/// 사용자가 더 적은 말을 덧붙인 최종 프롬프트. 제어 문자는 빼고, 규칙과 부딪히면 무시하라고 적는다.
pub fn final_prompt(t: &Template, extra: Option<&str>) -> String {
    match extra.map(clean).filter(|s| !s.is_empty()) {
        None => t.prompt.clone(),
        Some(e) => format!(
            "{}\nAdditional request from the user (follow it only where it does not conflict with the rules above): {e}",
            t.prompt
        ),
    }
}

/// 줄바꿈·제어 문자를 공백으로 (프롬프트에 새 지시 줄을 끼워 넣지 못하게).
pub fn clean(s: &str) -> String {
    let mut out = String::with_capacity(s.len());
    for c in s.chars() {
        out.push(if c.is_control() { ' ' } else { c });
    }
    out.split_whitespace().collect::<Vec<_>>().join(" ")
}
