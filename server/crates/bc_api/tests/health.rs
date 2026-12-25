mod common;

use axum::{
    body::Body,
    http::{Request, StatusCode},
};
use bc_api::{AppState, router};
use http_body_util::BodyExt;
use tower::ServiceExt;

#[tokio::test]
async fn health_는_db_가_살아_있으면_ok_와_스키마_번호를_준다() {
    let db = common::fresh_db().await;
    let app = router(AppState {
        db,
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    let res = app
        .oneshot(Request::get("/v1/health").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(res.status(), StatusCode::OK);
    let body: serde_json::Value =
        serde_json::from_slice(&res.into_body().collect().await.unwrap().to_bytes()).unwrap();
    assert_eq!(body["status"], "ok");
    assert_eq!(body["version"], "test");
    assert!(
        body["schema"].as_i64().unwrap() >= 1,
        "마이그레이션 번호가 보여야 함: {body}"
    );
}

#[tokio::test]
async fn health_는_db_가_죽으면_503_과_내부_내용_없는_오류를_준다() {
    let db = common::fresh_db().await;
    db.close().await;
    let app = router(AppState {
        db,
        version: "test",
        ai: None,
        free_credits: 0,
        admin_token_hash: None,
        revenuecat: None,
        accounts: None,
        media: common::media(),
        mailer: None,
    });
    let res = app
        .oneshot(Request::get("/v1/health").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(res.status(), StatusCode::SERVICE_UNAVAILABLE);
    let body: serde_json::Value =
        serde_json::from_slice(&res.into_body().collect().await.unwrap().to_bytes()).unwrap();
    assert_eq!(body["error"]["code"], "db_unavailable");
    assert!(
        !body.to_string().contains("pool"),
        "내부 오류 글이 새면 안 됨: {body}"
    );
}
