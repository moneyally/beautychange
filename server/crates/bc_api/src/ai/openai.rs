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

    /// 사진 없이 새로 그리기 (소담이 '그려 줘'를 받았을 때, POST /v1/images/generations). `images`·`mask` 는 쓰지 않는다.
    /// 문서: https://developers.openai.com/api/reference/resources/images/methods/generate
    fn generate(&self, _req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        Box::pin(async { Err(EditError::Fatal("새로 그리기를 못 해요".into())) })
    }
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

    fn generate(&self, req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        Box::pin(self.generate_inner(req))
    }
}

impl OpenAiImages {
    async fn generate_inner(&self, req: EditRequest) -> Result<Vec<Vec<u8>>, EditError> {
        let model = req.model.clone();
        let body = serde_json::json!({
            "model": req.model,
            "prompt": req.prompt,
            "size": req.size,
            "quality": req.quality,
            "n": req.n,
        });
        let resp = self
            .http
            .post(format!("{}/v1/images/generations", self.base))
            .bearer_auth(&self.key)
            .json(&body)
            .send()
            .await
            .map_err(lost)?;
        read_images(resp, &model).await
    }

    async fn edit_inner(&self, req: EditRequest) -> Result<Vec<Vec<u8>>, EditError> {
        let model = req.model.clone();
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
        read_images(resp, &model).await
    }
}

/// 이미지 답 (고치기·새로 그리기 같은 모양): data[].b64_json. 요금은 토큰으로 (`usage`, 소담 llm.image → _record).
async fn read_images(resp: reqwest::Response, model: &str) -> Result<Vec<Vec<u8>>, EditError> {
    let status = resp.status();
    let body: serde_json::Value = resp.json().await.map_err(lost)?;
    super::usage::record(model, &body["usage"]);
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
        super::usage::record(body_model(&body), &v["usage"]);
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

    fn respond<'a>(
        &'a self,
        body: serde_json::Value,
        on: &'a (dyn Fn(crate::ai::words::Chunk<'_>) + Send + Sync),
    ) -> BoxFut<'a, Result<serde_json::Value, EditError>> {
        Box::pin(self.stream_inner(body, on))
    }
}

impl OpenAiText {
    /// stream=true 로 보내고 SSE(`event: …\ndata: {json}\n\n`)를 읽는다. 문서:
    /// https://developers.openai.com/api/reference/resources/responses/streaming-events
    async fn stream_inner(
        &self,
        mut body: serde_json::Value,
        on: &(dyn Fn(crate::ai::words::Chunk<'_>) + Send + Sync),
    ) -> Result<serde_json::Value, EditError> {
        body["stream"] = serde_json::json!(true);
        let mut resp = self
            .http
            .post(format!("{}/v1/responses", self.base))
            .bearer_auth(&self.key)
            .json(&body)
            .send()
            .await
            .map_err(lost)?;
        let status = resp.status();
        if !status.is_success() {
            let v: serde_json::Value = resp.json().await.map_err(lost)?;
            let code = v["error"]["code"].as_str().unwrap_or_default();
            let message = v["error"]["message"].as_str().unwrap_or_default();
            return Err(classify(status.as_u16(), code, message));
        }
        let model = body_model(&body).to_string();
        let mut sse = Sse::default();
        while let Some(chunk) = resp.chunk().await.map_err(lost)? {
            for event in sse.feed(&chunk) {
                // 끝난 답(완료·덜 됨·실패)에 든 usage 를 센다 (실패해도 그때까지 쓴 값은 나간다).
                super::usage::record(&model, &event["response"]["usage"]);
                if let Some(done) = sse.handle(&event, on)? {
                    return Ok(done);
                }
            }
        }
        Err(EditError::Transient(
            "흘려 받던 답이 끝나지 않고 끊겼어요".into(),
        ))
    }
}

/// SSE 읽기 상태: 덜 온 줄, 지금까지 모인 생각 요약.
#[derive(Default)]
pub struct Sse {
    buf: String,
    summary: String,
}

impl Sse {
    /// 조각을 더하고, 다 온 이벤트의 data JSON 들을 돌려준다.
    pub fn feed(&mut self, chunk: &[u8]) -> Vec<serde_json::Value> {
        self.buf
            .push_str(&String::from_utf8_lossy(chunk).replace('\r', ""));
        let mut out = vec![];
        while let Some(end) = self.buf.find("\n\n") {
            let block: String = self.buf.drain(..end + 2).collect();
            let data: Vec<&str> = block
                .lines()
                .filter_map(|l| l.strip_prefix("data:"))
                .map(str::trim_start)
                .collect();
            if let Ok(v) = serde_json::from_str(&data.join("\n")) {
                out.push(v);
            }
        }
        out
    }

    /// 이벤트 하나. 끝(completed·incomplete)이면 완성된 응답.
    pub fn handle(
        &mut self,
        e: &serde_json::Value,
        on: &(dyn Fn(crate::ai::words::Chunk<'_>) + Send + Sync),
    ) -> Result<Option<serde_json::Value>, EditError> {
        use crate::ai::words::Chunk;
        match e["type"].as_str().unwrap_or_default() {
            "response.reasoning_summary_text.delta" => {
                self.summary
                    .push_str(e["delta"].as_str().unwrap_or_default());
                on(Chunk::Summary(&self.summary));
            }
            "response.reasoning_summary_part.added" => {
                if e["summary_index"].as_u64().unwrap_or(0) > 0
                    && !self.summary.is_empty()
                    && !self.summary.ends_with('\n')
                {
                    self.summary.push_str("\n\n");
                }
            }
            "response.output_text.delta" => {
                on(Chunk::Text(e["delta"].as_str().unwrap_or_default()))
            }
            "response.completed" | "response.incomplete" => return Ok(Some(e["response"].clone())),
            "response.failed" => {
                let err = &e["response"]["error"];
                return Err(classify(
                    500,
                    err["code"].as_str().unwrap_or_default(),
                    err["message"].as_str().unwrap_or_default(),
                ));
            }
            "error" => {
                return Err(classify(
                    500,
                    e["code"].as_str().unwrap_or_default(),
                    e["message"].as_str().unwrap_or_default(),
                ));
            }
            _ => {}
        }
        Ok(None)
    }
}

fn body_model(body: &serde_json::Value) -> &str {
    body["model"].as_str().unwrap_or_default()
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
    let m = message.to_lowercase();
    // 코드가 비어도 문구로 안전 거절을 알아본다 (이미지 API 는 400 + 'safety system' 문구로 오기도 한다).
    if code == "moderation_blocked"
        || code == "content_policy_violation"
        || (status == 400 && (m.contains("safety system") || m.contains("content policy")))
    {
        return EditError::Blocked;
    }
    match status {
        408 | 409 | 429 | 500..=599 => EditError::Transient(format!("{status} {code}")),
        _ => EditError::Fatal(format!("{status} {code} {message}")),
    }
}

#[cfg(test)]
mod sse_tests {
    use super::*;
    use crate::ai::words::Chunk;
    use std::sync::Mutex;

    /// 조각이 이벤트 중간에서 잘려 와도, 줄 끝이 \r\n 이어도 이벤트 하나로 읽는다.
    /// 생각 요약은 지금까지 모인 전체를, 답은 새 글자만 넘기고, 둘째 요약 단락 앞엔 빈 줄을 넣는다.
    #[test]
    fn reads_events_split_across_chunks() {
        let seen = Mutex::new(Vec::<String>::new());
        let on = |p: Chunk<'_>| {
            seen.lock().unwrap().push(match p {
                Chunk::Summary(s) => format!("S:{s}"),
                Chunk::Text(t) => format!("T:{t}"),
            })
        };
        let stream = concat!(
            "event: response.reasoning_summary_text.delta\r\n",
            "data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"Look\"}\r\n\r\n",
            "data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"ing\"}\n\n",
            "data: {\"type\":\"response.reasoning_summary_part.added\",\"summary_index\":1}\n\n",
            "data: {\"type\":\"response.reasoning_summary_text.delta\",\"delta\":\"Then\"}\n\n",
            "data: {\"type\":\"response.output_text.delta\",\"delta\":\"안녕\"}\n\n",
            "data: {\"type\":\"response.completed\",\"response\":{\"id\":\"r1\",\"output\":[]}}\n\n",
        );
        let mut sse = Sse::default();
        let mut done = None;
        for piece in stream.as_bytes().chunks(7) {
            for e in sse.feed(piece) {
                if let Some(v) = sse.handle(&e, &on).unwrap() {
                    done = Some(v);
                }
            }
        }
        assert_eq!(done.unwrap()["id"], "r1");
        assert_eq!(
            *seen.lock().unwrap(),
            ["S:Look", "S:Looking", "S:Looking\n\nThen", "T:안녕"]
        );
    }

    /// 흘려 받는 중에 온 오류는 다시 할지 나눠서 돌려준다.
    #[test]
    fn stream_errors_are_classified() {
        let on = |_: Chunk<'_>| {};
        let mut sse = Sse::default();
        let e = serde_json::json!({"type":"error","code":"rate_limit_exceeded","message":"slow"});
        assert!(matches!(sse.handle(&e, &on), Err(EditError::Transient(_))));
        let e = serde_json::json!({"type":"response.failed","response":{"error":{"code":"moderation_blocked"}}});
        assert_eq!(sse.handle(&e, &on), Err(EditError::Blocked));
    }

    /// 코드가 비어도 문구로 안전 거절을 알아본다 (그림 API 400). 다른 400 은 그대로 Fatal.
    #[test]
    fn safety_refusal_by_message() {
        assert_eq!(
            classify(400, "", "Your request was rejected by the safety system."),
            EditError::Blocked
        );
        assert!(matches!(
            classify(400, "invalid_value", "Invalid image"),
            EditError::Fatal(_)
        ));
    }
}
