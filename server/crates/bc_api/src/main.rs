use bc_api::{
    AppState,
    ai::{AiService, crypto::EncryptedStorage, openai::OpenAiImages, storage::LocalStorage},
    config::Config,
    db, router,
};
use std::{sync::Arc, time::Duration};
use tracing_subscriber::EnvFilter;

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    tracing_subscriber::fmt()
        .json()
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")),
        )
        .init();
    let cfg = Config::from_env()?;
    let pool = db::connect(&cfg.database_url, cfg.db_max_connections).await?;
    db::migrate(&pool).await?;

    let ai = match &cfg.openai_api_key {
        Some(key) => {
            let storage_key = cfg.storage_key.as_deref().ok_or_else(|| {
                anyhow::anyhow!("AI 를 켜려면 BC_STORAGE_KEY(사진 암호화 키)가 필요해요")
            })?;
            let editor = OpenAiImages::new(&cfg.openai_base_url, key, Duration::from_secs(170))?;
            let disk = Arc::new(LocalStorage::new(&cfg.storage_dir));
            Some(Arc::new(AiService {
                db: pool.clone(),
                storage: Arc::new(EncryptedStorage::new(disk, storage_key)?),
                editor: Arc::new(editor),
                retention_hours: cfg.retention_hours,
            }))
        }
        None => {
            tracing::warn!("OPENAI_API_KEY 가 없어 AI 템플릿을 끕니다");
            None
        }
    };
    if let Some(svc) = &ai {
        for n in 0..cfg.ai_workers {
            let svc = svc.clone();
            tokio::spawn(async move {
                loop {
                    match svc.work_once().await {
                        Ok(true) => {}
                        Ok(false) => tokio::time::sleep(Duration::from_millis(800)).await,
                        Err(e) => {
                            tracing::error!(worker = n, error = ?e, "AI 일꾼 오류");
                            tokio::time::sleep(Duration::from_secs(5)).await;
                        }
                    }
                }
            });
        }
        let svc = svc.clone();
        tokio::spawn(async move {
            loop {
                match svc.sweep().await {
                    Ok(n) if n > 0 => tracing::info!(purged = n, "24시간 지난 AI 사진 삭제"),
                    Ok(_) => {}
                    Err(e) => tracing::error!(error = ?e, "AI 정리 오류"),
                }
                tokio::time::sleep(Duration::from_secs(300)).await;
            }
        });
    }

    let state = AppState {
        db: pool,
        version: env!("CARGO_PKG_VERSION"),
        ai,
        free_credits: cfg.free_credits,
        admin_token_hash: cfg
            .admin_token
            .as_deref()
            .map(bc_api::ai::reports::admin_hash),
        revenuecat: cfg.revenuecat_auth.as_deref().map(|auth| {
            Arc::new(bc_api::revenuecat::Settings::new(
                auth,
                cfg.revenuecat_hmac.as_deref(),
                cfg.revenuecat_sandbox,
            ))
        }),
    };
    let listener = tokio::net::TcpListener::bind(cfg.listen).await?;
    tracing::info!(listen = %cfg.listen, "bc_api 시작");
    axum::serve(listener, router(state))
        .with_graceful_shutdown(async {
            let _ = tokio::signal::ctrl_c().await;
        })
        .await?;
    Ok(())
}
