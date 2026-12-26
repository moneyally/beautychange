mod common;

use bc_api::jobs::{PgQueue, Queue};
use serde_json::json;
use std::{collections::HashSet, time::Duration};

#[tokio::test]
async fn 여러_일꾼이_동시에_꺼내도_같은_작업을_두번_꺼내지_않는다() {
    let db = common::fresh_db().await;
    let q = PgQueue { db: db.clone() };
    for i in 0..20 {
        q.enqueue("erase", json!({ "n": i }), None).await.unwrap();
    }
    let mut tasks = Vec::new();
    for _ in 0..8 {
        let q = PgQueue { db: db.clone() };
        tasks.push(tokio::spawn(async move {
            let mut got = Vec::new();
            while let Some(j) = q.claim(&["erase"], Duration::from_secs(60)).await.unwrap() {
                got.push(j.id);
            }
            got
        }));
    }
    let mut all = Vec::new();
    for t in tasks {
        all.extend(t.await.unwrap());
    }
    let uniq: HashSet<_> = all.iter().collect();
    assert_eq!(all.len(), 20, "20개 다 꺼내야 함");
    assert_eq!(uniq.len(), 20, "겹쳐서 꺼낸 작업이 있음");
}

#[tokio::test]
async fn 다른_종류_작업은_꺼내지_않는다() {
    let db = common::fresh_db().await;
    let q = PgQueue { db };
    q.enqueue("upscale", json!({}), None).await.unwrap();
    assert!(
        q.claim(&["erase"], Duration::from_secs(60))
            .await
            .unwrap()
            .is_none()
    );
    assert!(
        q.claim(&["upscale"], Duration::from_secs(60))
            .await
            .unwrap()
            .is_some()
    );
}

#[tokio::test]
async fn 임대가_끝나면_다른_일꾼이_다시_꺼내고_늦은_완료_보고는_무시된다() {
    let db = common::fresh_db().await;
    let q = PgQueue { db };
    q.enqueue("erase", json!({}), None).await.unwrap();
    let first = q
        .claim(&["erase"], Duration::from_millis(200))
        .await
        .unwrap()
        .unwrap();
    assert!(
        q.claim(&["erase"], Duration::from_secs(60))
            .await
            .unwrap()
            .is_none(),
        "임대 중엔 못 꺼냄"
    );
    tokio::time::sleep(Duration::from_millis(400)).await;
    let second = q
        .claim(&["erase"], Duration::from_secs(60))
        .await
        .unwrap()
        .expect("임대 끝나면 다시 꺼냄");
    assert_eq!(second.id, first.id);
    assert_eq!(second.attempts, 2);
    assert!(
        !q.complete(&first, Some("late")).await.unwrap(),
        "죽었다 살아난 첫 일꾼의 보고는 무시"
    );
    assert!(q.complete(&second, Some("ok")).await.unwrap());
}

#[tokio::test]
async fn 실패하면_다시_시도하고_최대_횟수를_넘으면_failed() {
    let db = common::fresh_db().await;
    let q = PgQueue { db: db.clone() };
    let id = q.enqueue("erase", json!({}), None).await.unwrap();
    for _ in 0..3 {
        let j = q
            .claim(&["erase"], Duration::from_secs(60))
            .await
            .unwrap()
            .expect("다시 꺼낼 수 있어야 함");
        assert!(q.fail(&j, "boom", Duration::ZERO).await.unwrap());
    }
    let status: String = sqlx::query_scalar("SELECT status FROM ai_jobs WHERE id = $1")
        .bind(id)
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(status, "failed", "3번(max_attempts) 실패하면 멈춤");
    assert!(
        q.claim(&["erase"], Duration::from_secs(60))
            .await
            .unwrap()
            .is_none()
    );
}

#[tokio::test]
async fn 일꾼이_계속_죽어도_정한_횟수보다_많이_꺼내지_않는다() {
    let q = PgQueue {
        db: common::fresh_db().await,
    };
    q.enqueue("ai", json!({}), None).await.unwrap();
    let mut n = 0;
    while q
        .claim(&["ai"], Duration::from_millis(1))
        .await
        .unwrap()
        .is_some()
    {
        n += 1;
        assert!(n <= 3);
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    assert_eq!(n, 3);
}
