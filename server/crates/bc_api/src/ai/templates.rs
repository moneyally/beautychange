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
    pub agent: AgentSpec,
    /// 요금표·하루 달러 상한 (ai_templates.yaml costs).
    pub costs: super::usage::Costs,
    pub templates: HashMap<String, Template>,
}

/// 소담 (ADR 0075): 생각·답을 쓰는 글 모델, 한 번에 받는 사진 수, 한 사람 24시간 횟수.
#[derive(Debug, Deserialize)]
pub struct AgentSpec {
    pub model: String,
    /// 생각 요약 옮기기·'지금 하는 일' 한 줄 짓기.
    pub helper: String,
    pub max_photos: usize,
    pub daily: i64,
    /// 취향 기억 최대 줄 수 (폰에만 둔다, 서버는 받을 때 이만큼만).
    pub memory_max: usize,
    /// 그림 모델에 늘 붙이는 공통 규칙 (얼굴 지키기 등, ai_templates.yaml defaults.rules).
    pub rules: String,
}

#[derive(Debug, Deserialize)]
pub struct Template {
    pub inputs: usize,
    pub other_person: Vec<bool>,
    pub credits: i64,
    pub size: String,
    pub custom_prompt: bool,
    /// '더 적기' 말이 꼭 있어야 한다 (말로 고치기).
    #[serde(default)]
    pub prompt_required: bool,
    /// 붓으로 칠한 마스크가 꼭 있어야 한다 (지우기). 사진 칸은 하나.
    #[serde(default)]
    pub mask: bool,
    /// 앱에 고르기 단추(옷·배경…)가 있다 → 고른 말이 장면의 기본값보다 앞선다.
    #[serde(default)]
    pub options: bool,
    /// 소담이 받는 대화 템플릿 (사진 0~agent.max_photos 장 + 말).
    #[serde(default)]
    pub agent: bool,
    pub prompt: String,
}

impl Template {
    pub fn needs_other_consent(&self) -> bool {
        self.other_person.iter().any(|b| *b)
    }
}

/// 소담이 받는 대화 템플릿 id (하나뿐이다, bc_tool 이 본다).
pub fn agent_template() -> &'static str {
    catalog()
        .templates
        .iter()
        .find(|(_, t)| t.agent)
        .map_or("", |(k, _)| k.as_str())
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
        Some(e) if t.options => format!(
            "{}\nThe user chose the clothes, backdrop, hair and expression below. Where a choice differs from the description above, use the user's choice. Every other rule above still applies, above all the face and identity: {e}",
            t.prompt
        ),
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

/// 앱의 글자 칸과 같게 센다: 보이는 글자 하나 = 하나 (이모지·합쳐진 글자도).
/// 보이는 글자 하나에 부호를 끝없이 붙이는 글도 있어서 낱글자 수도 열 배에서 막는다.
pub fn too_long(s: &str, max: usize) -> bool {
    use unicode_segmentation::UnicodeSegmentation;
    s.chars().count() > max * 10 || s.graphemes(true).count() > max
}

/// 결과 크기. 템플릿 size 가 "match" 면 첫 사진 비율에 맞춘 `가로x세로` (OpenAI 이미지 고치기의 직접 크기 규칙:
/// 두 변 16 의 배수·3840 이하·비율 1:3~3:1·전체 655,360~8,294,400 픽셀 — developers.openai.com images 문서).
/// 픽셀 수는 세로 템플릿(1024×1536)과 같게 둔다. 사진 크기를 못 읽으면 "auto" (문서 기본값).
pub fn output_size(t: &Template, first: Option<(u32, u32)>) -> String {
    if t.size != "match" {
        return t.size.clone();
    }
    match_size(first)
}

/// 첫 사진 비율에 맞춘 크기 ([output_size] 의 "match"). 소담이 사진을 고칠 때도 쓴다.
pub fn match_size(first: Option<(u32, u32)>) -> String {
    let Some((w, h)) = first.filter(|(w, h)| *w > 0 && *h > 0) else {
        return "auto".into();
    };
    const PIXELS: f64 = 1024.0 * 1536.0;
    let r = (f64::from(w) / f64::from(h)).clamp(1.0 / 3.0, 3.0);
    let snap = |v: f64| ((v / 16.0).round() as u32 * 16).clamp(16, 3840);
    let (mut ow, mut oh) = (snap((PIXELS * r).sqrt()), snap((PIXELS / r).sqrt()));
    // 반올림으로 비율이 3:1 을 넘지 않게 긴 쪽을 한 칸 줄인다.
    while ow > oh * 3 {
        ow -= 16;
    }
    while oh > ow * 3 {
        oh -= 16;
    }
    format!("{ow}x{oh}")
}

/// PNG 머리(IHDR)에서 가로·세로. 앱은 사진을 PNG 로 보낸다 (ai_upload.dart). 다른 형식은 None.
pub fn png_size(b: &[u8]) -> Option<(u32, u32)> {
    if b.len() < 24 || !b.starts_with(b"\x89PNG\r\n\x1a\n") || &b[12..16] != b"IHDR" {
        return None;
    }
    let w = u32::from_be_bytes(b[16..20].try_into().ok()?);
    let h = u32::from_be_bytes(b[20..24].try_into().ok()?);
    Some((w, h))
}

/// 마스크 한 장의 가장 큰 크기. openai-python images.edit 의 mask 설명: "less than 4MB".
pub const MASK_MAX_BYTES: usize = 4 * 1024 * 1024;

/// 마스크 검사: PNG · 첫 사진과 같은 가로·세로 · 투명도(알파 또는 tRNS)가 있음 · 4MB 미만.
/// 완전 투명(알파 0)인 곳이 고칠 곳이다 (openai-python images.edit mask 설명).
pub fn mask_ok(mask: &[u8], first: Option<(u32, u32)>) -> bool {
    let (Some(size), Some(want)) = (png_size(mask), first) else {
        return false;
    };
    mask.len() < MASK_MAX_BYTES && size == want && png_has_alpha(mask)
}

/// IHDR 색 종류가 알파를 가진 것(4 회색+알파, 6 RGBA)이거나 IDAT 앞에 tRNS 조각이 있으면 true.
pub fn png_has_alpha(b: &[u8]) -> bool {
    if png_size(b).is_none() || b.len() < 26 {
        return false;
    }
    if matches!(b[25], 4 | 6) {
        return true;
    }
    // 조각: 길이(4) 종류(4) 내용(길이) CRC(4). IHDR 뒤부터 IDAT 전까지 tRNS 를 찾는다.
    let mut i = 8;
    while i + 8 <= b.len() {
        let len = u32::from_be_bytes([b[i], b[i + 1], b[i + 2], b[i + 3]]) as usize;
        let kind = &b[i + 4..i + 8];
        if kind == b"tRNS" {
            return true;
        }
        if kind == b"IDAT" || kind == b"IEND" {
            return false;
        }
        i = match i.checked_add(12 + len) {
            Some(n) => n,
            None => return false,
        };
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    /// 고르기 단추가 있는 템플릿은 고른 말이 기본값(흰 배경·네이비 정장)보다 앞서고, 얼굴 규칙은 그대로 남는다.
    /// 단추가 없는 템플릿에서는 지금처럼 적은 말이 규칙을 못 이긴다.
    #[test]
    fn choices_replace_defaults_but_not_the_face_rules() {
        let cat = catalog();
        let id = &cat.templates["id_photo_studio"];
        assert!(id.options);
        let p = final_prompt(id, Some("검정 정장, 하늘색 배경"));
        assert!(p.starts_with(&id.prompt));
        assert!(p.contains("use the user's choice"));
        assert!(p.contains("above all the face and identity"));
        assert!(p.ends_with("검정 정장, 하늘색 배경"));
        assert_eq!(final_prompt(id, Some("  \n ")), id.prompt);

        let plain = &cat.templates["studio_profile"];
        assert!(!plain.options);
        let p = final_prompt(plain, Some("파란 배경"));
        assert!(p.contains("only where it does not conflict"));
    }

    /// 고개가 기울어도 정면으로, 그리고 규격으로 자를 여백이 남게.
    #[test]
    fn id_photo_asks_for_a_straight_head_with_room_to_crop() {
        let p = &catalog().templates["id_photo_studio"].prompt;
        for want in [
            "even if it is tilted or turned",
            "over a third of the frame height",
            "both shoulders inside",
        ] {
            assert!(p.contains(want), "{want}");
        }
    }
}
