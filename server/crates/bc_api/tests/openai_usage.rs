//! 진짜 OpenAI 손님(openai.rs)이 답에 든 토큰 수를 요금으로 세는지: 이 컴퓨터에 띄운 가짜 OpenAI 로 본다.
//! (흘려 받기 SSE 끝 이벤트·글 한 번 답·그림 답 셋 다.)

use axum::{Router, routing::post};
use bc_api::ai::{
    openai::{EditRequest, ImageEditor, OpenAiImages, OpenAiText},
    usage,
    words::{Chunk, TextModel},
};
use serde_json::json;
use std::{sync::Arc, time::Duration};

async fn fake_openai() -> String {
    let sse = concat!(
        "event: response.created\n",
        "data: {\"type\":\"response.created\",\"response\":{\"id\":\"r1\",\"usage\":null}}\n\n",
        "data: {\"type\":\"response.output_text.delta\",\"delta\":\"안녕\"}\n\n",
        "data: {\"type\":\"response.completed\",\"response\":{\"id\":\"r1\",\"output\":[],",
        "\"usage\":{\"input_tokens\":3000,\"output_tokens\":200,",
        "\"input_tokens_details\":{\"cached_tokens\":2048,\"cache_write_tokens\":512}}}}\n\n",
    );
    let app = Router::new()
        .route(
            "/v1/responses",
            post(move |body: String| async move {
                if body.contains("\"stream\":true") {
                    ([("content-type", "text/event-stream")], sse.to_string())
                } else {
                    (
                        [("content-type", "application/json")],
                        json!({ "output": [{ "type": "message", "content": [{ "type": "output_text", "text": "{}" }] }],
                            "usage": { "input_tokens": 100, "output_tokens": 10 } })
                        .to_string(),
                    )
                }
            }),
        )
        .route(
            "/v1/images/edits",
            post(|| async {
                axum::Json(json!({ "data": [{ "b64_json": "aGk=" }],
                    "usage": { "input_tokens": 700, "output_tokens": 1500, "total_tokens": 2200 } }))
            }),
        );
    let l = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = l.local_addr().unwrap();
    tokio::spawn(async move { axum::serve(l, app).await.unwrap() });
    format!("http://{addr}")
}

#[tokio::test]
async fn 흘려_받기_글_그림_답의_토큰을_요금으로_센다() {
    let base = fake_openai().await;
    let text = OpenAiText::new(&base, "k", Duration::from_secs(10)).unwrap();
    let images = OpenAiImages::new(&base, "k", Duration::from_secs(10)).unwrap();
    let meter = Arc::new(usage::Meter::default());
    usage::metered(meter.clone(), async {
        let on = |_: Chunk<'_>| {};
        let done = usage::purpose(
            "agent",
            text.respond(json!({ "model": "gpt-6-luna", "input": [] }), &on),
        )
        .await
        .unwrap();
        assert_eq!(done["id"], "r1");
        usage::purpose(
            "helper",
            text.ask(json!({ "model": "gpt-6-luna", "input": [] })),
        )
        .await
        .unwrap();
        usage::purpose(
            "image",
            images.edit(EditRequest {
                model: "gpt-image-2.5-sunburst".into(),
                prompt: "p".into(),
                size: "1024x1024".into(),
                quality: "medium".into(),
                n: 1,
                images: vec![(b"png".to_vec(), "image/png")],
                mask: None,
            }),
        )
        .await
        .unwrap();
    })
    .await;
    let lines = meter.lines();
    let got: Vec<(&str, usage::Tokens)> = lines.iter().map(|l| (l.purpose, l.tokens)).collect();
    assert_eq!(
        got,
        [
            (
                "agent",
                usage::Tokens {
                    input: 3000,
                    cached: 2048,
                    written: 512,
                    output: 200
                }
            ),
            (
                "helper",
                usage::Tokens {
                    input: 100,
                    output: 10,
                    ..Default::default()
                }
            ),
            (
                "image",
                usage::Tokens {
                    input: 700,
                    output: 1500,
                    ..Default::default()
                }
            ),
        ],
        "흘려 받기는 끝 이벤트에서 한 번만"
    );
    let c = usage::costs();
    assert_eq!(
        lines[2].micro,
        700 * 8 + 1500 * 30,
        "그림 모델 요금표 [8, 2, 30]"
    );
    assert_eq!(
        meter.total_micro(),
        lines.iter().map(|l| l.micro).sum::<i64>()
    );
    assert!(c.micro("gpt-6-luna", lines[0].tokens) > 0);
}
