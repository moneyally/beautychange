//! OpenAI 이미지 고치기 (POST /v1/images/edits). 사진은 여러 장(최대 16, GPT 이미지 모델) 넣을 수 있다.
//! 문서: https://developers.openai.com/api/reference/resources/images/methods/edit
//!
//! 오류는 세 갈래로 나눈다:
//! - Blocked: 안전 정책 거절 → 다시 하지 않고 크레딧을 돌려준다.
//! - Transient: 429·5xx·연결 실패 → 작업 줄이 나중에 다시.
//! - Timeout: 답을 기다리다 끊음 → 그쪽은 만들고 요금을 매겼을 수 있어 딱 한 번만 더.
//! - Fatal: 키·모델 문제 → 다시 해도 안 됨 (운영자가 봐야 함), 크레딧은 돌려준다.

use crate::storage::BoxFut;
use base64::{Engine, engine::general_purpose::STANDARD};
use std::time::Duration;

#[derive(Debug, Clone)]
pub struct EditRequest {
    pub model: String,
    pub prompt: String,
    pub size: String,
    pub quality: String,
    pub n: u32,
    /// (바이트, mime)
    pub images: Vec<(Vec<u8>, &'static str)>,
    /// PNG, 알파 0 = 고칠 곳. 첫 사진에 걸린다 (openai-python images.edit mask 설명).
    pub mask: Option<Vec<u8>>,
}

#[derive(Debug, thiserror::Error, PartialEq, Eq)]
pub enum EditError {
    #[error("blocked by safety system")]
    Blocked,
    #[error("transient: {0}")]
    Transient(String),
    #[error("timeout")]
    Timeout,
    #[error("fatal: {0}")]
    Fatal(String),
}

pub trait ImageEditor: Send + Sync {
    /// 결과 사진(PNG 바이트) n장.
    fn edit(&self, req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>>;
}

pub struct OpenAiImages {
    http: reqwest::Client,
    base: String,
    key: String,
}

impl OpenAiImages {
    pub fn new(base: &str, key: &str, timeout: Duration) -> anyhow::Result<Self> {
        Ok(Self {
            http: reqwest::Client::builder()
                .use_preconfigured_tls(crate::ai::crypto::tls_client_config()?)
                .timeout(timeout)
                .build()?,
            base: base.trim_end_matches('/').to_string(),
            key: key.to_string(),
        })
    }
}

impl ImageEditor for OpenAiImages {
    fn edit(&self, req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        Box::pin(self.edit_inner(req))
    }
}

impl OpenAiImages {
    async fn edit_inner(&self, req: EditRequest) -> Result<Vec<Vec<u8>>, EditError> {
        let mut form = reqwest::multipart::Form::new()
            .text("model", req.model)
            .text("prompt", req.prompt)
            .text("size", req.size)
            .text("quality", req.quality)
            .text("n", req.n.to_string());
        for (i, (bytes, mime)) in req.images.into_iter().enumerate() {
            let ext = mime.rsplit('/').next().unwrap_or("png");
            let part = reqwest::multipart::Part::bytes(bytes)
                .file_name(format!("image_{}.{ext}", i + 1))
                .mime_str(mime)
                .map_err(|e| EditError::Fatal(e.to_string()))?;
            form = form.part("image[]", part);
        }
        if let Some(mask) = req.mask {
            let part = reqwest::multipart::Part::bytes(mask)
                .file_name("mask.png")
                .mime_str("image/png")
                .map_err(|e| EditError::Fatal(e.to_string()))?;
            form = form.part("mask", part);
        }
        let resp = self
            .http
            .post(format!("{}/v1/images/edits", self.base))
            .bearer_auth(&self.key)
            .multipart(form)
            .send()
            .await
            .map_err(lost)?;
        let status = resp.status();
        let body: serde_json::Value = resp.json().await.map_err(lost)?;
        if !status.is_success() {
            let code = body["error"]["code"].as_str().unwrap_or_default();
            let message = body["error"]["message"].as_str().unwrap_or_default();
            return Err(classify(status.as_u16(), code, message));
        }
        let data = body["data"].as_array().cloned().unwrap_or_default();
        if data.is_empty() {
            return Err(EditError::Transient("결과가 비었어요".into()));
        }
        data.iter()
            .map(|d| {
                let b64 = d["b64_json"]
                    .as_str()
                    .ok_or_else(|| EditError::Transient("b64_json 이 없어요".into()))?;
                STANDARD
                    .decode(b64)
                    .map_err(|e| EditError::Transient(format!("base64: {e}")))
            })
            .collect()
    }
}

/// 글 모델 (POST /v1/responses). 문서: https://developers.openai.com/api/docs/guides/structured-outputs
pub struct OpenAiText {
    http: reqwest::Client,
    base: String,
    key: String,
}

impl OpenAiText {
    pub fn new(base: &str, key: &str, timeout: Duration) -> anyhow::Result<Self> {
        let OpenAiImages { http, base, key } = OpenAiImages::new(base, key, timeout)?;
        Ok(Self { http, base, key })
    }

    async fn ask_inner(&self, body: serde_json::Value) -> Result<String, EditError> {
        let resp = self
            .http
            .post(format!("{}/v1/responses", self.base))
            .bearer_auth(&self.key)
            .json(&body)
            .send()
            .await
            .map_err(lost)?;
        let status = resp.status();
        let v: serde_json::Value = resp.json().await.map_err(lost)?;
        if !status.is_success() {
            let code = v["error"]["code"].as_str().unwrap_or_default();
            let message = v["error"]["message"].as_str().unwrap_or_default();
            return Err(classify(status.as_u16(), code, message));
        }
        // output[] 의 message → content[] 의 output_text. 거절이면 refusal 이 온다.
        let parts = v["output"]
            .as_array()
            .into_iter()
            .flatten()
            .filter(|o| o["type"] == "message")
            .flat_map(|o| o["content"].as_array().into_iter().flatten());
        for p in parts {
            match p["type"].as_str() {
                Some("output_text") => return Ok(p["text"].as_str().unwrap_or_default().into()),
                Some("refusal") => return Err(EditError::Blocked),
                _ => {}
            }
        }
        Err(EditError::Transient("글이 비었어요".into()))
    }
}

impl crate::ai::words::TextModel for OpenAiText {
    fn ask(&self, body: serde_json::Value) -> BoxFut<'_, Result<String, EditError>> {
        Box::pin(self.ask_inner(body))
    }
}

/// 답을 못 받은 오류.
fn lost(e: reqwest::Error) -> EditError {
    if e.is_timeout() && !e.is_connect() {
        EditError::Timeout
    } else {
        EditError::Transient(e.to_string())
    }
}

/// HTTP 상태·오류 코드 → 다시 할지.
pub fn classify(status: u16, code: &str, message: &str) -> EditError {
    if code == "moderation_blocked" || code == "content_policy_violation" {
        return EditError::Blocked;
    }
    match status {
        408 | 409 | 429 | 500..=599 => EditError::Transient(format!("{status} {code}")),
        _ => EditError::Fatal(format!("{status} {code} {message}")),
    }
}
