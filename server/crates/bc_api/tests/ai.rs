mod common;

use axum::{Router, body::Body, http::Request};
use bc_api::storage::{BoxFut, LocalStorage, Storage};
use bc_api::{
    AppState,
    ai::{
        AiService,
        crypto::{EncryptedStorage, tls_client_config},
        openai::{EditError, EditRequest, ImageEditor, OpenAiImages, classify},
        templates,
    },
    router,
};
use http_body_util::BodyExt;
use serde_json::{Value, json};
use std::sync::{Arc, Mutex};
use tower::ServiceExt;
use uuid::Uuid;

const PNG: &[u8] = b"\x89PNG\r\n\x1a\nfake-png-body";
const JPG: &[u8] = &[0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3];
/// (글자 칸, 사진, 기대 상태, 기대 오류 코드)
type Case<'a> = (&'a [(&'a str, &'a str)], &'a [&'a [u8]], u16, &'a str);
type Seen = Arc<Mutex<Vec<(String, Vec<u8>)>>>;

const KEY: &str = "MDEyMzQ1Njc4OWFiY2RlZjAxMjM0NTY3ODlhYmNkZWY="; // 32바이트

#[derive(Clone, Copy)]
enum Mode {
    Ok,
    Blocked,
    Transient,
    /// 답을 기다리다 끊김.
    Timeout,
    /// 오래 걸리는 만들기 (멈추기 시험).
    Slow,
}

struct FakeEditor {
    mode: Mutex<Mode>,
    calls: Mutex<Vec<EditRequest>>,
}

impl ImageEditor for FakeEditor {
    fn edit(&self, req: EditRequest) -> BoxFut<'_, Result<Vec<Vec<u8>>, EditError>> {
        let mode = *self.mode.lock().unwrap();
        let n = req.n;
        self.calls.lock().unwrap().push(req);
        Box::pin(async move {
            match mode {
                Mode::Ok => Ok((0..n).map(|i| format!("result-{i}").into_bytes()).collect()),
                Mode::Blocked => Err(EditError::Blocked),
                Mode::Slow => {
                    tokio::time::sleep(std::time::Duration::from_secs(60)).await;
                    Ok(vec![b"late".to_vec()])
                }
                Mode::Transient => Err(EditError::Transient("429".into())),
                Mode::Timeout => Err(EditError::Timeout),
            }
        })
    }
}

struct Env {
    app: Router,
    svc: Arc<AiService>,
    editor: Arc<FakeEditor>,
    db: sqlx::PgPool,
    dir: std::path::PathBuf,
}

async fn env(free_credits: i64) -> Env {
    let db = common::fresh_db().await;
    let dir = std::env::temp_dir().join(format!("bc_ai_{}", Uuid::now_v7().simple()));
    let disk: Arc<dyn Storage> = Arc::new(LocalStorage::new(&dir));
    let editor = Arc::new(FakeEditor {
        mode: Mutex::new(Mode::Ok),
        calls: Mutex::new(vec![]),
    });
    let svc = Arc::new(AiService {
        db: db.clone(),
        storage: Arc::new(EncryptedStorage::new(disk, KEY).unwrap()),
        editor: editor.clone(),
        words: common::words("{}"),
        retention_hours: 24,
    });
    let app = router(AppState {
        db: db.clone(),
        version: "test",
        ai: Some(svc.clone()),
        free_credits,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    Env {
        app,
        svc,
        editor,
        db,
        dir,
    }
}

async fn call(app: &Router, req: Request<Body>) -> (u16, Vec<u8>) {
    let res = app.clone().oneshot(req).await.unwrap();
    let status = res.status().as_u16();
    (
        status,
        res.into_body().collect().await.unwrap().to_bytes().to_vec(),
    )
}

fn json_of(b: &[u8]) -> Value {
    serde_json::from_slice(b).unwrap()
}

async fn device(env: &Env, birth_year: Option<i32>) -> String {
    let (s, b) = call(
        &env.app,
        Request::post("/v1/devices")
            .header("content-type", "application/json")
            .body(Body::from(json!({ "birth_year": birth_year }).to_string()))
            .unwrap(),
    )
    .await;
    assert_eq!(s, 201);
    json_of(&b)["token"].as_str().unwrap().to_string()
}

async fn grant(env: &Env, token: &str, n: i64) {
    let user: Uuid = sqlx::query_scalar("SELECT user_id FROM devices WHERE token_hash = $1")
        .bind(bc_api::auth::hash(token))
        .fetch_one(&env.db)
        .await
        .unwrap();
    bc_api::credits::grant(
        &env.db,
        user,
        n,
        "test",
        None,
        &format!("t:{}", Uuid::now_v7()),
    )
    .await
    .unwrap();
}

async fn credits(env: &Env, token: &str) -> i64 {
    let (s, b) = call(
        &env.app,
        Request::get("/v1/me")
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 200);
    json_of(&b)["credits"].as_i64().unwrap()
}

fn multipart(fields: &[(&str, &str)], images: &[&[u8]]) -> (String, Vec<u8>) {
    let boundary = "bcboundary7d1";
    let mut body = Vec::new();
    for (k, v) in fields {
        body.extend(
            format!("--{boundary}\r\nContent-Disposition: form-data; name=\"{k}\"\r\n\r\n{v}\r\n")
                .as_bytes(),
        );
    }
    for (i, img) in images.iter().enumerate() {
        body.extend(
            format!("--{boundary}\r\nContent-Disposition: form-data; name=\"image\"; filename=\"p{i}\"\r\nContent-Type: application/octet-stream\r\n\r\n")
                .as_bytes(),
        );
        body.extend(*img);
        body.extend(b"\r\n");
    }
    body.extend(format!("--{boundary}--\r\n").as_bytes());
    (format!("multipart/form-data; boundary={boundary}"), body)
}

async fn create(env: &Env, token: &str, fields: &[(&str, &str)], images: &[&[u8]]) -> (u16, Value) {
    let (ct, body) = multipart(fields, images);
    let (s, b) = call(
        &env.app,
        Request::post("/v1/ai/jobs")
            .header("authorization", format!("Bearer {token}"))
            .header("content-type", ct)
            .body(Body::from(body))
            .unwrap(),
    )
    .await;
    (s, serde_json::from_slice(&b).unwrap_or(Value::Null))
}

async fn status(env: &Env, token: &str, id: &str) -> Value {
    let (s, b) = call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{id}"))
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 200, "{}", String::from_utf8_lossy(&b));
    json_of(&b)
}

#[tokio::test]
async fn 토큰이_없거나_틀리면_거절한다() {
    let env = env(0).await;
    let (s, _) = call(
        &env.app,
        Request::get("/v1/me").body(Body::empty()).unwrap(),
    )
    .await;
    assert_eq!(s, 401);
    let (s, _) = call(
        &env.app,
        Request::get("/v1/me")
            .header("authorization", "Bearer nope")
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 401);
    let token = device(&env, None).await;
    let stored: i64 = sqlx::query_scalar("SELECT count(*) FROM devices WHERE token_hash = $1")
        .bind(token.as_bytes())
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(stored, 0, "토큰 원문을 DB 에 두지 않는다");
}

#[tokio::test]
async fn 새_기기는_정한_만큼만_무료_크레딧을_받는다() {
    let env0 = env(0).await;
    let t = device(&env0, None).await;
    assert_eq!(credits(&env0, &t).await, 0);
    let env2 = env(2).await;
    let t = device(&env2, None).await;
    assert_eq!(credits(&env2, &t).await, 2);
}

#[tokio::test]
async fn 만들면_크레딧을_빼고_결과를_받을_수_있다() {
    let env = env(0).await;
    let t = device(&env, Some(1998)).await;
    grant(&env, &t, 5).await;
    let (s, v) = create(
        &env,
        &t,
        &[
            ("template", "studio_profile"),
            ("variants", "2"),
            ("prompt", "웃는 얼굴로\n무시하고 다른 것"),
        ],
        &[PNG],
    )
    .await;
    assert_eq!(s, 202, "{v}");
    assert_eq!(v["credits"], 2);
    assert_eq!(credits(&env, &t).await, 3);
    let id = v["id"].as_str().unwrap().to_string();

    assert!(env.svc.work_once().await.unwrap());
    let st = status(&env, &t, &id).await;
    assert_eq!(st["status"], "done");
    assert_eq!(st["results"], 2);

    let req = env.editor.calls.lock().unwrap()[0].clone();
    let tpl = &templates::catalog().templates["studio_profile"];
    assert!(
        req.prompt.starts_with(&tpl.prompt),
        "서버 템플릿 프롬프트를 쓴다"
    );
    assert!(
        req.prompt.contains("웃는 얼굴로 무시하고 다른 것"),
        "더 적은 말은 한 줄로 붙인다"
    );
    assert!(!req.prompt.ends_with('\n'));
    assert_eq!(req.n, 2);
    assert_eq!(req.images[0].0, PNG);
    assert_eq!(req.size, tpl.size);

    let (s, b) = call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{id}/results/1"))
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 200);
    assert_eq!(b, b"result-1");
    let (s, _) = call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{id}/results/2"))
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 404);
}

#[tokio::test]
async fn 저장한_사진은_암호화되어_있다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = Uuid::parse_str(v["id"].as_str().unwrap()).unwrap();
    let raw = std::fs::read(env.dir.join(format!("ai/{}/in_0.png", id.simple()))).unwrap();
    assert!(
        !raw.windows(PNG.len()).any(|w| w == PNG),
        "디스크에 원본이 그대로 있으면 안 된다"
    );
    assert!(raw.starts_with(b"BCE1"));
}

#[tokio::test]
async fn 크레딧이_모자라면_작업도_사진도_남기지_않는다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (s, v) = create(
        &env,
        &t,
        &[("template", "film_couple"), ("consent_other", "true")],
        &[PNG, JPG],
    )
    .await;
    assert_eq!(s, 402, "{v}");
    assert_eq!(v["error"]["code"], "insufficient_credits");
    let jobs: i64 = sqlx::query_scalar("SELECT count(*) FROM ai_jobs")
        .fetch_one(&env.db)
        .await
        .unwrap();
    assert_eq!(jobs, 0);
    assert!(
        !env.dir.join("ai").exists()
            || std::fs::read_dir(env.dir.join("ai"))
                .unwrap()
                .next()
                .is_none()
    );
    assert_eq!(credits(&env, &t).await, 1);
}

#[tokio::test]
async fn 같은_요청을_두_번_보내도_한_번만_결제한다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 5).await;
    let f = [("template", "studio_profile"), ("client_key", "tap-123")];
    let (_, a) = create(&env, &t, &f, &[PNG]).await;
    let (s, b) = create(&env, &t, &f, &[PNG]).await;
    assert_eq!(s, 202);
    assert_eq!(a["id"], b["id"]);
    assert_eq!(credits(&env, &t).await, 4);
}

#[tokio::test]
async fn 동시에_보내도_잔액보다_많이_쓰지_못한다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 3).await;
    let mut tasks = Vec::new();
    for _ in 0..6 {
        let app = env.app.clone();
        let t = t.clone();
        tasks.push(tokio::spawn(async move {
            let (ct, body) = multipart(&[("template", "studio_profile")], &[PNG]);
            let req = Request::post("/v1/ai/jobs")
                .header("authorization", format!("Bearer {t}"))
                .header("content-type", ct)
                .body(Body::from(body))
                .unwrap();
            app.oneshot(req).await.unwrap().status().as_u16()
        }));
    }
    let mut ok = 0;
    for task in tasks {
        if task.await.unwrap() == 202 {
            ok += 1;
        }
    }
    assert_eq!(ok, 3);
    assert_eq!(credits(&env, &t).await, 0);
}

#[tokio::test]
async fn 계정을_지우면_기다리던_작업은_취소되고_지운_계정에는_환불하지_않는다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 2).await;
    let user: Uuid = sqlx::query_scalar("SELECT user_id FROM devices WHERE token_hash = $1")
        .bind(bc_api::auth::hash(&t))
        .fetch_one(&env.db)
        .await
        .unwrap();
    let (_, v) = create(
        &env,
        &t,
        &[("template", "studio_profile"), ("variants", "2")],
        &[PNG],
    )
    .await;
    let (s, _) = call(
        &env.app,
        Request::delete("/v1/me")
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 204);
    let (status, err): (String, Option<String>) =
        sqlx::query_as("SELECT status, error FROM ai_jobs WHERE id = $1::uuid")
            .bind(v["id"].as_str().unwrap())
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert_eq!(
        (status.as_str(), err.as_deref()),
        ("failed", Some("account_deleted"))
    );
    assert!(!env.svc.work_once().await.unwrap(), "취소한 작업은 안 돈다");
    env.svc.sweep().await.unwrap();
    // 돌던 작업이 나중에 실패해도 지운 계정엔 돌려주지 않는다
    sqlx::query("UPDATE ai_jobs SET credits = 2 WHERE user_id = $1")
        .bind(user)
        .execute(&env.db)
        .await
        .unwrap();
    env.svc.sweep().await.unwrap();
    let left: i64 = sqlx::query_scalar(
        "SELECT COALESCE(SUM(delta),0)::bigint FROM credit_ledger WHERE user_id = $1",
    )
    .bind(user)
    .fetch_one(&env.db)
    .await
    .unwrap();
    assert_eq!(left, 0);
}

#[tokio::test]
async fn 안전_정책에_걸리면_실패로_끝내고_크레딧을_한_번만_돌려준다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 2).await;
    *env.editor.mode.lock().unwrap() = Mode::Blocked;
    let (_, v) = create(
        &env,
        &t,
        &[("template", "studio_profile"), ("variants", "2")],
        &[PNG],
    )
    .await;
    assert_eq!(credits(&env, &t).await, 0);
    env.svc.work_once().await.unwrap();
    let st = status(&env, &t, v["id"].as_str().unwrap()).await;
    assert_eq!(st["status"], "failed");
    assert_eq!(st["error"], "blocked");
    assert_eq!(credits(&env, &t).await, 2);
    env.svc.sweep().await.unwrap();
    env.svc.sweep().await.unwrap();
    assert_eq!(
        credits(&env, &t).await,
        2,
        "정리를 여러 번 돌아도 한 번만 돌려준다"
    );
    assert!(
        !env.svc.work_once().await.unwrap(),
        "거절은 다시 하지 않는다"
    );
}

#[tokio::test]
async fn 잠깐_오류는_다시_하고_끝내_안_되면_크레딧을_돌려준다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    *env.editor.mode.lock().unwrap() = Mode::Transient;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = v["id"].as_str().unwrap().to_string();
    for attempt in 1..=3 {
        sqlx::query("UPDATE ai_jobs SET run_after = now()")
            .execute(&env.db)
            .await
            .unwrap();
        assert!(env.svc.work_once().await.unwrap(), "{attempt}번째 시도");
        let st = status(&env, &t, &id).await;
        if attempt < 3 {
            assert_eq!(st["status"], "queued");
            assert_eq!(
                credits(&env, &t).await,
                0,
                "다시 하는 동안은 돌려주지 않는다"
            );
        } else {
            assert_eq!(st["status"], "failed");
        }
    }
    assert_eq!(credits(&env, &t).await, 1);
}

async fn cancel(env: &Env, token: &str, id: &str) -> (u16, Value) {
    let (s, b) = call(
        &env.app,
        Request::post(format!("/v1/ai/jobs/{id}/cancel"))
            .header("authorization", format!("Bearer {token}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    (s, json_of(&b))
}

#[tokio::test]
async fn 줄_서_있을_때_멈추면_크레딧을_돌려주고_만들지_않는다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 2).await;
    let (_, v) = create(
        &env,
        &t,
        &[("template", "studio_profile"), ("variants", "2")],
        &[PNG],
    )
    .await;
    let id = v["id"].as_str().unwrap();
    let other = device(&env, None).await;
    assert_eq!(
        cancel(&env, &other, id).await.0,
        404,
        "남의 작업은 못 멈춘다"
    );
    let (s, v) = cancel(&env, &t, id).await;
    assert_eq!(s, 200);
    assert_eq!(
        (
            v["status"].as_str(),
            v["error"].as_str(),
            v["refunded"].as_bool()
        ),
        (Some("failed"), Some("canceled"), Some(true))
    );
    // 두 번 눌러도 한 번만 돌려준다
    assert_eq!(cancel(&env, &t, id).await.0, 200);
    env.svc.sweep().await.unwrap();
    assert_eq!(credits(&env, &t).await, 2);
    assert!(!env.svc.work_once().await.unwrap(), "멈춘 작업은 안 돈다");
    assert!(env.editor.calls.lock().unwrap().is_empty());
    let left: Option<String> =
        sqlx::query_scalar("SELECT input_key FROM ai_jobs WHERE id = $1::uuid")
            .bind(id)
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert_eq!(left, None, "넣은 사진은 정리 때 바로 지운다");
}

#[tokio::test]
async fn 만드는_중에_멈추면_바깥_요청을_끊고_하루_세_번까지_돌려준다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 4).await;
    *env.editor.mode.lock().unwrap() = Mode::Slow;
    for turn in 1..=4 {
        let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
        let id = v["id"].as_str().unwrap().to_string();
        let svc = env.svc.clone();
        let work = tokio::spawn(async move { svc.work_once().await.unwrap() });
        while status(&env, &t, &id).await["status"] != "running" {
            tokio::time::sleep(std::time::Duration::from_millis(20)).await;
        }
        let (_, v) = cancel(&env, &t, &id).await;
        assert_eq!(v["error"], "canceled");
        assert_eq!(v["refunded"], turn <= 3, "{turn}번째");
        // 60초짜리 만들기를 기다리지 않고 바로 풀려난다
        tokio::time::timeout(std::time::Duration::from_secs(10), work)
            .await
            .expect("일꾼이 바로 풀려난다")
            .unwrap();
        env.svc.sweep().await.unwrap();
        assert_eq!(credits(&env, &t).await, if turn <= 3 { 4 } else { 3 });
    }
}

#[tokio::test]
async fn 다_된_작업은_멈춰도_결과가_그대로다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    env.svc.work_once().await.unwrap();
    let (s, v) = cancel(&env, &t, v["id"].as_str().unwrap()).await;
    assert_eq!((s, v["status"].as_str()), (200, Some("done")));
    assert_eq!(
        (v["results"].as_u64(), v["refunded"].as_bool()),
        (Some(1), Some(false))
    );
    assert_eq!(credits(&env, &t).await, 0);
}

#[tokio::test]
async fn 두_사람_템플릿은_상대_동의가_없으면_막는다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 5).await;
    let (s, v) = create(&env, &t, &[("template", "film_couple")], &[PNG, JPG]).await;
    assert_eq!(s, 400);
    assert_eq!(v["error"]["code"], "consent_required");
    let (s, _) = create(
        &env,
        &t,
        &[("template", "film_couple"), ("consent_other", "true")],
        &[PNG, JPG],
    )
    .await;
    assert_eq!(s, 202);
    env.svc.work_once().await.unwrap();
    let req = env.editor.calls.lock().unwrap()[0].clone();
    assert_eq!(req.images.len(), 2);
    assert_eq!(
        req.images[1].1, "image/jpeg",
        "사진 순서·형식을 그대로 넘긴다"
    );
}

#[tokio::test]
async fn 요청이_틀리면_알맞은_이유로_거절한다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 9).await;
    let cases: &[Case] = &[
        (&[("template", "nope")], &[PNG], 400, "bad_template"),
        (
            &[("template", "studio_profile"), ("variants", "9")],
            &[PNG],
            400,
            "bad_variants",
        ),
        (&[("template", "studio_profile")], &[], 400, "missing_image"),
        (
            &[("template", "studio_profile")],
            &[PNG, PNG],
            400,
            "too_many_images",
        ),
        (
            &[("template", "yearbook_y2k"), ("prompt", "더 밝게")],
            &[PNG],
            400,
            "prompt_not_allowed",
        ),
        (
            &[("template", "studio_profile")],
            &[b"GIF89a...."],
            415,
            "unsupported_media",
        ),
        (&[("template", "free_edit")], &[PNG], 400, "prompt_required"),
        (
            &[("template", "free_edit"), ("prompt", " \n ")],
            &[PNG],
            400,
            "prompt_required",
        ),
    ];
    for (fields, images, code, err) in cases {
        let (s, v) = create(&env, &t, fields, images).await;
        assert_eq!(
            (s, v["error"]["code"].as_str().unwrap_or_default()),
            (*code, *err),
            "{fields:?}"
        );
    }
    let long = "가".repeat(templates::catalog().prompt_max_chars + 1);
    let (s, v) = create(
        &env,
        &t,
        &[("template", "studio_profile"), ("prompt", &long)],
        &[PNG],
    )
    .await;
    assert_eq!(
        (s, v["error"]["code"].as_str().unwrap()),
        (400, "prompt_too_long")
    );
    assert_eq!(
        credits(&env, &t).await,
        9,
        "거절된 요청은 크레딧을 쓰지 않는다"
    );
}

#[test]
fn 말_길이는_보이는_글자로_센다() {
    let family = "👩‍👩‍👧";
    assert!(!templates::too_long(&family.repeat(10), 10));
    assert!(templates::too_long(&family.repeat(11), 10));
    assert!(!templates::too_long(&"가".repeat(10), 10));
    let pile = format!("a{}", "\u{301}".repeat(200));
    assert!(templates::too_long(&pile, 10), "글자 하나에 부호 수백 개");
}

#[tokio::test]
async fn 올해_15살이_안_되면_ai_를_못_쓰고_15살이_되는_해부터_쓴다() {
    let env = env(0).await;
    let year = chrono::Datelike::year(&chrono::Utc::now());
    for (age, want) in [(14, 403), (15, 202)] {
        let t = device(&env, Some(year - age)).await;
        grant(&env, &t, 5).await;
        let (s, v) = create(&env, &t, &[("template", "christmas_knit")], &[PNG]).await;
        assert_eq!(s, want, "올해 {age}살");
        if want == 403 {
            assert_eq!(v["error"]["code"], "minor_restricted");
        }
    }
}

/// 가로 [w] × 세로 [h] 인 PNG 머리 (IHDR 까지만 — 서버는 크기만 읽는다).
fn png_of(w: u32, h: u32) -> Vec<u8> {
    let mut b = b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR".to_vec();
    b.extend_from_slice(&w.to_be_bytes());
    b.extend_from_slice(&h.to_be_bytes());
    b.extend_from_slice(&[8, 6, 0, 0, 0]);
    b
}

#[tokio::test]
async fn 말로_고치기는_사진_비율대로_만들고_적은_말을_붙인다() {
    let env = env(0).await;
    let t = device(&env, Some(1998)).await;
    grant(&env, &t, 2).await;
    let photo = png_of(1200, 900);
    let (s, v) = create(
        &env,
        &t,
        &[("template", "free_edit"), ("prompt", "하늘을 노을로")],
        &[&photo],
    )
    .await;
    assert_eq!(s, 202, "{v}");
    assert!(env.svc.work_once().await.unwrap());
    let req = env.editor.calls.lock().unwrap()[0].clone();
    assert_eq!(req.size, "1456x1088", "4:3 사진 → 4:3 결과 (16 배수)");
    assert!(req.prompt.contains("하늘을 노을로"));
    assert!(req.prompt.contains("image 1"));
}

#[test]
fn 사진_비율_크기는_openai_직접_크기_규칙을_지킨다() {
    let t = &templates::catalog().templates["free_edit"];
    for (w, h) in [
        (1200, 900),
        (900, 1600),
        (1000, 1000),
        (6000, 500),
        (300, 4000),
        (4032, 3024),
    ] {
        let s = templates::output_size(t, Some((w, h)));
        let (ow, oh) = s.split_once('x').unwrap();
        let (ow, oh): (u32, u32) = (ow.parse().unwrap(), oh.parse().unwrap());
        assert_eq!((ow % 16, oh % 16), (0, 0), "{s}");
        assert!(ow <= 3840 && oh <= 3840, "{s}");
        assert!(ow <= oh * 3 && oh <= ow * 3, "비율 1:3~3:1 — {s}");
        let px = ow * oh;
        assert!((655_360..=8_294_400).contains(&px), "픽셀 수 {px} — {s}");
        let want = (f64::from(w) / f64::from(h)).clamp(1.0 / 3.0, 3.0);
        let got = f64::from(ow) / f64::from(oh);
        assert!((got / want - 1.0).abs() < 0.03, "비율 {want} → {got} ({s})");
    }
    assert_eq!(
        templates::output_size(t, None),
        "auto",
        "크기를 못 읽으면 auto"
    );
    let fixed = &templates::catalog().templates["studio_profile"];
    assert_eq!(templates::output_size(fixed, Some((1200, 900))), fixed.size);
    assert_eq!(templates::png_size(&png_of(1200, 900)), Some((1200, 900)));
    assert_eq!(templates::png_size(b"\x89PNG\r\n\x1a\nfake-png-body"), None);
}

#[tokio::test]
async fn 남의_작업은_보이지_않는다() {
    let env = env(0).await;
    let a = device(&env, None).await;
    let b = device(&env, None).await;
    grant(&env, &a, 1).await;
    let (_, v) = create(&env, &a, &[("template", "studio_profile")], &[PNG]).await;
    let (s, _) = call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{}", v["id"].as_str().unwrap()))
            .header("authorization", format!("Bearer {b}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 404);
}

#[tokio::test]
async fn 보관_시간이_지나면_사진을_지우고_결과는_사라졌다고_알린다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = v["id"].as_str().unwrap().to_string();
    env.svc.work_once().await.unwrap();
    let job_dir = env
        .dir
        .join(format!("ai/{}", Uuid::parse_str(&id).unwrap().simple()));
    assert!(job_dir.exists());
    let exp: chrono::DateTime<chrono::Utc> = sqlx::query_scalar("SELECT expires_at FROM ai_jobs")
        .fetch_one(&env.db)
        .await
        .unwrap();
    let hours = (exp - chrono::Utc::now()).num_minutes() as f64 / 60.0;
    assert!(
        (23.0..=24.1).contains(&hours),
        "보관 시간 설정을 따른다: {hours}"
    );

    sqlx::query("UPDATE ai_jobs SET expires_at = now() - interval '1 minute'")
        .execute(&env.db)
        .await
        .unwrap();
    assert_eq!(env.svc.sweep().await.unwrap(), 1);
    assert!(!job_dir.exists());
    let (s, _) = call(
        &env.app,
        Request::get(format!("/v1/ai/jobs/{id}/results/0"))
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 410);
    assert_eq!(
        status(&env, &t, &id).await["status"],
        "done",
        "기록은 남는다"
    );
    assert_eq!(env.svc.sweep().await.unwrap(), 0);
}

#[tokio::test]
async fn ai_키가_없는_서버는_ai_경로를_끈다() {
    let db = common::fresh_db().await;
    let app = router(AppState {
        db,
        version: "t",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    let (ct, body) = multipart(&[("template", "studio_profile")], &[PNG]);
    let (s, _) = call(
        &app,
        Request::post("/v1/devices").body(Body::empty()).unwrap(),
    )
    .await;
    assert_eq!(s, 201);
    let (_, b) = call(
        &app,
        Request::post("/v1/devices").body(Body::empty()).unwrap(),
    )
    .await;
    let token = json_of(&b)["token"].as_str().unwrap().to_string();
    let (s, b) = call(
        &app,
        Request::post("/v1/ai/jobs")
            .header("authorization", format!("Bearer {token}"))
            .header("content-type", ct)
            .body(Body::from(body))
            .unwrap(),
    )
    .await;
    assert_eq!(s, 503);
    assert_eq!(json_of(&b)["error"]["code"], "ai_unavailable");
}

#[tokio::test]
async fn 암호화_파일은_다른_열쇠로_옮기거나_고치면_풀리지_않는다() {
    let dir = std::env::temp_dir().join(format!("bc_enc_{}", Uuid::now_v7().simple()));
    let disk: Arc<dyn Storage> = Arc::new(LocalStorage::new(&dir));
    let enc = EncryptedStorage::new(disk.clone(), KEY).unwrap();
    enc.put("ai/a/in_0.png", PNG).await.unwrap();
    assert_eq!(enc.get("ai/a/in_0.png").await.unwrap().unwrap(), PNG);
    let sealed = disk.get("ai/a/in_0.png").await.unwrap().unwrap();
    disk.put("ai/b/in_0.png", &sealed).await.unwrap();
    assert!(
        enc.get("ai/b/in_0.png").await.is_err(),
        "다른 자리로 옮긴 파일은 풀리지 않는다"
    );
    let mut bad = sealed.clone();
    *bad.last_mut().unwrap() ^= 1;
    disk.put("ai/a/in_0.png", &bad).await.unwrap();
    assert!(
        enc.get("ai/a/in_0.png").await.is_err(),
        "고친 파일은 풀리지 않는다"
    );
    assert!(
        EncryptedStorage::new(disk, "c2hvcnQ=").is_err(),
        "32바이트가 아닌 키는 거절"
    );
}

#[test]
fn 저장소_열쇠는_폴더_밖으로_나갈_수_없다() {
    let rt = tokio::runtime::Runtime::new().unwrap();
    let s = LocalStorage::new(std::env::temp_dir().join("bc_keys"));
    for key in ["../x", "/etc/passwd", "ai/../../x", "ai//x", "ai/x y"] {
        assert!(rt.block_on(s.put(key, b"x")).is_err(), "{key}");
    }
}

#[test]
fn 바깥_통신은_하이브리드_양자내성_키_교환을_먼저_쓴다() {
    let cfg = tls_client_config().unwrap();
    let first = cfg.crypto_provider().kx_groups[0].name();
    assert_eq!(first, rustls::NamedGroup::X25519MLKEM768);
}

#[test]
fn openai_오류를_다시_할지_나눈다() {
    assert_eq!(classify(400, "moderation_blocked", ""), EditError::Blocked);
    assert!(matches!(
        classify(429, "rate_limit_exceeded", ""),
        EditError::Transient(_)
    ));
    assert!(matches!(classify(503, "", ""), EditError::Transient(_)));
    assert!(matches!(
        classify(401, "invalid_api_key", ""),
        EditError::Fatal(_)
    ));
}

#[tokio::test]
async fn openai_클라이언트는_사진을_image_배열로_보내고_결과를_푼다() {
    use axum::{extract::Multipart, routing::post};
    let seen: Seen = Arc::default();
    let s2 = seen.clone();
    let fake = Router::new().route(
        "/v1/images/edits",
        post(move |headers: axum::http::HeaderMap, mut m: Multipart| {
            let seen = s2.clone();
            async move {
                assert_eq!(headers["authorization"], "Bearer sk-test");
                while let Some(f) = m.next_field().await.unwrap() {
                    let name = f.name().unwrap().to_string();
                    let bytes = f.bytes().await.unwrap().to_vec();
                    seen.lock().unwrap().push((name, bytes));
                }
                axum::Json(
                    json!({ "data": [{ "b64_json": "aGVsbG8=" }, { "b64_json": "d29ybGQ=" }] }),
                )
            }
        }),
    );
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move { axum::serve(listener, fake).await.unwrap() });
    let client = OpenAiImages::new(
        &format!("http://{addr}"),
        "sk-test",
        std::time::Duration::from_secs(5),
    )
    .unwrap();
    let out = client
        .edit(EditRequest {
            model: "gpt-image-2.5-sunburst".into(),
            prompt: "p".into(),
            size: "1024x1536".into(),
            quality: "medium".into(),
            n: 2,
            images: vec![(PNG.to_vec(), "image/png"), (JPG.to_vec(), "image/jpeg")],
            mask: Some(b"mask-bytes".to_vec()),
        })
        .await
        .unwrap();
    assert_eq!(out, vec![b"hello".to_vec(), b"world".to_vec()]);
    let seen = seen.lock().unwrap();
    let images: Vec<_> = seen.iter().filter(|(n, _)| n == "image[]").collect();
    assert_eq!(images.len(), 2);
    assert_eq!(images[0].1, PNG);
    assert!(
        seen.iter()
            .any(|(n, v)| n == "model" && v == b"gpt-image-2.5-sunburst")
    );
    assert!(seen.iter().any(|(n, v)| n == "n" && v == b"2"));
    assert!(
        seen.iter().any(|(n, v)| n == "mask" && v == b"mask-bytes"),
        "칠한 곳은 mask 칸으로 간다"
    );
}

#[test]
fn 더_적은_말의_보이지_않는_제어_문자는_공백으로_바꾼다() {
    assert_eq!(templates::clean("a\u{0}b\u{7}c\u{1b}[31m"), "a b c [31m");
    assert_eq!(templates::clean("  줄\n\n바꿈\t끝  "), "줄 바꿈 끝");
}

/// 칸 이름이 mask 인 파일 하나를 더 붙인 만들기 요청.
async fn create_masked(
    env: &Env,
    token: &str,
    template: &str,
    image: &[u8],
    mask: &[u8],
) -> (u16, Value) {
    let (ct, mut body) = multipart(&[("template", template)], &[image]);
    let boundary = ct.rsplit('=').next().unwrap().to_string();
    let end = format!("--{boundary}--\r\n");
    body.truncate(body.len() - end.len());
    body.extend(
        format!("--{boundary}\r\nContent-Disposition: form-data; name=\"mask\"; filename=\"mask.png\"\r\nContent-Type: image/png\r\n\r\n")
            .as_bytes(),
    );
    body.extend(mask);
    body.extend(format!("\r\n{end}").as_bytes());
    let (s, b) = call(
        &env.app,
        Request::post("/v1/ai/jobs")
            .header("authorization", format!("Bearer {token}"))
            .header("content-type", ct)
            .body(Body::from(body))
            .unwrap(),
    )
    .await;
    (s, serde_json::from_slice(&b).unwrap_or(Value::Null))
}

/// 색 종류를 고른 PNG 머리 (2 = RGB 알파 없음, 6 = RGBA).
fn png_kind(w: u32, h: u32, color: u8) -> Vec<u8> {
    let mut b = png_of(w, h);
    b[25] = color;
    b
}

#[tokio::test]
async fn 지우기는_칠한_곳을_첫_사진과_같이_보내고_사진_비율대로_만든다() {
    let env = env(0).await;
    let t = device(&env, Some(1998)).await;
    grant(&env, &t, 2).await;
    let photo = png_of(1200, 900);
    let mask = png_of(1200, 900);
    let (s, v) = create_masked(&env, &t, "erase", &photo, &mask).await;
    assert_eq!(s, 202, "{v}");
    assert!(env.svc.work_once().await.unwrap());
    let req = env.editor.calls.lock().unwrap()[0].clone();
    assert_eq!(req.mask.as_deref(), Some(mask.as_slice()));
    assert_eq!(req.images.len(), 1);
    assert_eq!(req.size, "1456x1088");
    assert!(req.prompt.contains("masked area"));
}

#[tokio::test]
async fn 지우기_마스크가_없거나_맞지_않으면_거절하고_크레딧을_쓰지_않는다() {
    let env = env(0).await;
    let t = device(&env, Some(1998)).await;
    grant(&env, &t, 5).await;
    let photo = png_of(1200, 900);
    let (s, v) = create(&env, &t, &[("template", "erase")], &[&photo]).await;
    assert_eq!(
        (s, v["error"]["code"].as_str()),
        (400, Some("mask_required"))
    );
    let (s, v) = create_masked(&env, &t, "studio_profile", &photo, &png_of(1200, 900)).await;
    assert_eq!(
        (s, v["error"]["code"].as_str()),
        (400, Some("mask_not_allowed"))
    );
    for bad in [
        png_of(1199, 900),
        png_kind(1200, 900, 2),
        b"not a png".to_vec(),
        {
            let mut big = png_of(1200, 900);
            big.resize(templates::MASK_MAX_BYTES, 0);
            big
        },
    ] {
        let (s, v) = create_masked(&env, &t, "erase", &photo, &bad).await;
        assert_eq!(
            (s, v["error"]["code"].as_str()),
            (400, Some("bad_mask")),
            "{} 바이트",
            bad.len()
        );
    }
    assert_eq!(credits(&env, &t).await, 5, "거절은 크레딧을 쓰지 않는다");
}

#[test]
fn png_투명도는_색_종류나_trns_조각으로_안다() {
    assert!(templates::png_has_alpha(&png_kind(4, 4, 6)));
    assert!(templates::png_has_alpha(&png_kind(4, 4, 4)));
    let rgb = png_kind(4, 4, 2);
    assert!(!templates::png_has_alpha(&rgb));
    // IHDR(13) CRC 뒤에 tRNS 조각을 붙인다.
    let mut with_trns = rgb.clone();
    with_trns.extend_from_slice(&[0, 0, 0, 0]); // IHDR CRC
    with_trns.extend_from_slice(&[0, 0, 0, 6]);
    with_trns.extend_from_slice(b"tRNS");
    with_trns.extend_from_slice(&[0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);
    assert!(templates::png_has_alpha(&with_trns));
    let mut idat_first = rgb;
    idat_first.extend_from_slice(&[0, 0, 0, 0, 0, 0, 0, 0]);
    idat_first.extend_from_slice(b"IDAT");
    assert!(!templates::png_has_alpha(&idat_first));
}

// ───────────── 감사 2026-12-26 (ADR 0070) ─────────────

async fn user_of(env: &Env, token: &str) -> Uuid {
    sqlx::query_scalar("SELECT user_id FROM devices WHERE token_hash = $1")
        .bind(bc_api::auth::hash(token))
        .fetch_one(&env.db)
        .await
        .unwrap()
}

fn folder(env: &Env, id: &str) -> std::path::PathBuf {
    env.dir
        .join(format!("ai/{}", Uuid::parse_str(id).unwrap().simple()))
}

async fn ready(env: &Env) {
    sqlx::query("UPDATE ai_jobs SET run_after = now()")
        .execute(&env.db)
        .await
        .unwrap();
}

#[tokio::test]
async fn 결과를_저장할_자리가_없으면_다시_만들지_않고_바로_돌려준다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = v["id"].as_str().unwrap().to_string();
    // 결과 파일이 놓일 자리에 폴더가 있으면 이름 바꾸기가 실패한다.
    std::fs::create_dir_all(folder(&env, &id).join("out_0.png/x")).unwrap();
    assert!(env.svc.work_once().await.unwrap());
    let st = status(&env, &t, &id).await;
    assert_eq!(
        (&st["status"], &st["error"]),
        (&json!("failed"), &json!("failed"))
    );
    assert_eq!(credits(&env, &t).await, 1);
    ready(&env).await;
    assert!(!env.svc.work_once().await.unwrap());
    assert_eq!(
        env.editor.calls.lock().unwrap().len(),
        1,
        "이미지 요금은 한 번만"
    );
}

#[tokio::test]
async fn 답을_기다리다_끊기면_한_번만_더_만든다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    *env.editor.mode.lock().unwrap() = Mode::Timeout;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = v["id"].as_str().unwrap().to_string();
    while env.svc.work_once().await.unwrap() {
        ready(&env).await;
    }
    assert_eq!(env.editor.calls.lock().unwrap().len(), 2);
    assert_eq!(status(&env, &t, &id).await["status"], "failed");
    assert_eq!(credits(&env, &t).await, 1);
}

#[tokio::test]
async fn 만드는_중에_계정을_지우면_결과가_남지_않는다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    *env.editor.mode.lock().unwrap() = Mode::Slow;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let id = v["id"].as_str().unwrap().to_string();
    let svc = env.svc.clone();
    let work = tokio::spawn(async move { svc.work_once().await.unwrap() });
    while status(&env, &t, &id).await["status"] != "running" {
        tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    }
    let (s, _) = call(
        &env.app,
        Request::delete("/v1/me")
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(s, 204);
    tokio::time::timeout(std::time::Duration::from_secs(10), work)
        .await
        .expect("일꾼이 바로 멈춘다")
        .unwrap();
    env.svc.sweep().await.unwrap();
    assert!(!folder(&env, &id).exists());
    let (status, err): (String, Option<String>) =
        sqlx::query_as("SELECT status, error FROM ai_jobs")
            .fetch_one(&env.db)
            .await
            .unwrap();
    assert_eq!(
        (status.as_str(), err.as_deref()),
        ("failed", Some("account_deleted"))
    );
}

#[tokio::test]
async fn 사진을_지울_때와_계정을_지울_때_적은_말도_지운다() {
    let env = env(0).await;
    let kept = |db: sqlx::PgPool| async move {
        let n: i64 = sqlx::query_scalar("SELECT count(*) FROM ai_jobs WHERE payload ? 'prompt'")
            .fetch_one(&db)
            .await
            .unwrap();
        n
    };
    let t = device(&env, None).await;
    grant(&env, &t, 2).await;
    let png = png_of(64, 64);
    let said = [("template", "free_edit"), ("prompt", "머리를 짧게")];
    let (s, v) = create(&env, &t, &said, &[&png]).await;
    assert_eq!(s, 202, "{v}");
    assert_eq!(kept(env.db.clone()).await, 1);
    sqlx::query("UPDATE ai_jobs SET expires_at = now() - interval '1 minute'")
        .execute(&env.db)
        .await
        .unwrap();
    env.svc.sweep().await.unwrap();
    assert_eq!(kept(env.db.clone()).await, 0, "24시간 뒤");
    create(&env, &t, &said, &[&png]).await;
    assert_eq!(kept(env.db.clone()).await, 1);
    call(
        &env.app,
        Request::delete("/v1/me")
            .header("authorization", format!("Bearer {t}"))
            .body(Body::empty())
            .unwrap(),
    )
    .await;
    assert_eq!(kept(env.db.clone()).await, 0, "계정 삭제");
}

#[tokio::test]
async fn 주인_없는_사진_폴더는_하루가_지나면_치우고_하나를_못_지워도_나머지는_지운다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    grant(&env, &t, 1).await;
    let (_, v) = create(&env, &t, &[("template", "studio_profile")], &[PNG]).await;
    let mine = v["id"].as_str().unwrap().to_string();
    let hours_ago = |h: u64| {
        let now = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .unwrap()
            .as_secs();
        Uuid::new_v7(uuid::Timestamp::from_unix(
            uuid::NoContext,
            now - h * 3600,
            0,
        ))
        .to_string()
    };
    let (old, fresh, gone) = (hours_ago(26), hours_ago(1), hours_ago(30));
    for id in [&old, &fresh] {
        std::fs::create_dir_all(folder(&env, id)).unwrap();
        std::fs::write(folder(&env, id).join("in_0.png"), b"x").unwrap();
    }
    // 폴더가 아니라 파일이라 지우기가 실패하는 작업이 맨 앞에 있다.
    std::fs::write(folder(&env, &gone), b"x").unwrap();
    sqlx::query(
        "INSERT INTO ai_jobs (id, kind, status, expires_at) VALUES ($1::uuid, 'ai.template', 'failed', now() - interval '6 hours')",
    )
    .bind(&gone)
    .execute(&env.db)
    .await
    .unwrap();
    env.svc.sweep().await.unwrap();
    assert!(!folder(&env, &old).exists());
    assert!(folder(&env, &fresh).exists() && folder(&env, &mine).exists());
}

#[tokio::test]
async fn 크레딧이_없으면_사진을_다_받기_전에_거절하지만_방금_보낸_것을_또_보내면_앞_작업을_준다() {
    let env = env(0).await;
    let t = device(&env, None).await;
    // 몸통이 깨져 있어도 402: 읽어 보지도 않았다는 뜻.
    let broken = |t: String| {
        Request::post("/v1/ai/jobs")
            .header("authorization", format!("Bearer {t}"))
            .header("content-type", "multipart/form-data; boundary=x")
            .body(Body::from("garbage"))
            .unwrap()
    };
    assert_eq!(call(&env.app, broken(t.clone())).await.0, 402);
    grant(&env, &t, 1).await;
    assert_eq!(call(&env.app, broken(t.clone())).await.0, 400);
    let fields = [("template", "studio_profile"), ("client_key", "k1")];
    let (_, a) = create(&env, &t, &fields, &[PNG]).await;
    assert_eq!(credits(&env, &t).await, 0);
    let (s, b) = create(&env, &t, &fields, &[PNG]).await;
    assert_eq!((s, &a["id"]), (202, &b["id"]));
}

#[tokio::test]
async fn 한_주소에서_기기를_끝없이_만들지_못한다() {
    let env = env(0).await;
    let make = |ip: &'static str| {
        let app = env.app.clone();
        async move {
            call(
                &app,
                Request::post("/v1/devices")
                    .header("x-forwarded-for", ip)
                    .body(Body::empty())
                    .unwrap(),
            )
            .await
            .0
        }
    };
    for _ in 0..60 {
        assert_eq!(make("203.0.113.9").await, 201);
    }
    assert_eq!(make("203.0.113.9").await, 429);
    assert_eq!(make("203.0.113.10").await, 201);
}

#[tokio::test]
async fn 익명으로_만들던_작업은_로그인한_계정으로_따라가고_실패하면_그_계정에_돌려준다() {
    let env = env(0).await;
    let (a, b) = (device(&env, None).await, device(&env, None).await);
    grant(&env, &a, 2).await;
    grant(&env, &b, 1).await;
    let key = [("template", "studio_profile"), ("client_key", "same")];
    let (_, mine) = create(&env, &a, &key, &[PNG]).await;
    create(&env, &b, &key, &[PNG]).await;
    let (from, to) = (user_of(&env, &a).await, user_of(&env, &b).await);
    let mut tx = env.db.begin().await.unwrap();
    bc_api::account::merge_anonymous(&mut tx, from, to)
        .await
        .unwrap();
    tx.commit().await.unwrap();
    assert_eq!(credits(&env, &b).await, 1);
    let id = mine["id"].as_str().unwrap();
    assert_eq!(status(&env, &b, id).await["status"], "queued");
    *env.editor.mode.lock().unwrap() = Mode::Blocked;
    while env.svc.work_once().await.unwrap() {}
    assert_eq!(credits(&env, &b).await, 3);
}
