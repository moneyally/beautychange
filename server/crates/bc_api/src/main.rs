use bc_api::{
    AppState,
    ai::{
        AiService,
        crypto::EncryptedStorage,
        openai::{OpenAiImages, OpenAiText},
    },
    config::Config,
    db, router,
    storage::LocalStorage,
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
            // 카메라 앞에서 기다리는 일이라 오래 붙잡지 않는다.
            let words = OpenAiText::new(&cfg.openai_base_url, key, Duration::from_secs(20))?;
            let disk = Arc::new(LocalStorage::new(&cfg.storage_dir));
            Some(Arc::new(AiService {
                db: pool.clone(),
                storage: Arc::new(EncryptedStorage::new(disk, storage_key)?),
                editor: Arc::new(editor),
                words: Arc::new(words),
                retention_hours: cfg.retention_hours,
            }))
        }
        None => {
            tracing::warn!("OPENAI_API_KEY 가 없어 AI 템플릿을 끕니다");
            None
        }
    };
    let (stop, stopping) = tokio::sync::watch::channel(false);
    let mut workers = tokio::task::JoinSet::new();
    if let Some(svc) = &ai {
        for n in 0..cfg.ai_workers {
            let svc = svc.clone();
            let mut stopping = stopping.clone();
            workers.spawn(async move {
                while !*stopping.borrow() {
                    let rest = match svc.work_once().await {
                        Ok(true) => continue,
                        Ok(false) => Duration::from_millis(800),
                        Err(e) => {
                            tracing::error!(worker = n, error = ?e, "AI 일꾼 오류");
                            Duration::from_secs(5)
                        }
                    };
                    let _ = tokio::time::timeout(rest, stopping.changed()).await;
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
    } else {
        // AI 를 꺼도 끄기 전에 받은 사진은 약속한 시간에 지운다.
        let (db, dir, hours) = (pool.clone(), cfg.storage_dir.clone(), cfg.retention_hours);
        tokio::spawn(async move {
            let disk = LocalStorage::new(dir);
            loop {
                if let Err(e) = bc_api::ai::purge(&db, &disk, hours).await {
                    tracing::error!(error = ?e, "AI 정리 오류");
                }
                tokio::time::sleep(Duration::from_secs(3600)).await;
            }
        });
    }

    {
        // PRO 기간 크레딧 (ADR 0030): 구독 중이면 기간마다 넣고, 끝나면 안 쓴 것만 거둔다.
        let db = pool.clone();
        tokio::spawn(async move {
            loop {
                match bc_api::pro_credits::sweep(&db).await {
                    Ok((closed, opened)) if closed + opened > 0 => {
                        tracing::info!(closed, opened, "PRO 기간 크레딧 정리")
                    }
                    Ok(_) => {}
                    Err(e) => tracing::error!(error = ?e, "PRO 기간 크레딧 오류"),
                }
                tokio::time::sleep(Duration::from_secs(600)).await;
            }
        });
    }

    {
        // 분석 이벤트: 보관 기간이 지나면 지운다 (ADR 0047).
        let db = pool.clone();
        let days = cfg.event_keep_days;
        tokio::spawn(async move {
            loop {
                match bc_api::events::sweep(&db, days).await {
                    Ok(n) if n > 0 => tracing::info!(deleted = n, "보관 기간 지난 이벤트 삭제"),
                    Ok(_) => {}
                    Err(e) => tracing::error!(error = ?e, "이벤트 정리 오류"),
                }
                for _ in 0..12 {
                    match bc_api::events::too_big(&db, bc_api::events::TABLE_MAX_BYTES).await {
                        Ok(full) => bc_api::events::pause(full),
                        Err(e) => tracing::error!(error = ?e, "이벤트 표 크기 재기 오류"),
                    }
                    tokio::time::sleep(Duration::from_secs(300)).await;
                }
            }
        });
    }

    let accounts = build_accounts(&cfg)?;
    {
        let db = pool.clone();
        let accounts = accounts.clone();
        tokio::spawn(async move {
            loop {
                match bc_api::account::work_outbox(&db, accounts.as_deref()).await {
                    Ok(n) if n > 0 => tracing::info!(sent = n, "Apple 연결 끊기 보냄"),
                    Ok(_) => {}
                    Err(e) => tracing::error!(error = ?e, "outbox 오류"),
                }
                tokio::time::sleep(Duration::from_secs(60)).await;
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
        accounts,
        mailer: build_mailer(&cfg)?,
        media: Arc::new(LocalStorage::new(&cfg.storage_dir)),
    };
    let listener = tokio::net::TcpListener::bind(cfg.listen).await?;
    tracing::info!(listen = %cfg.listen, "bc_api 시작");
    axum::serve(listener, router(state))
        .with_graceful_shutdown(async move {
            asked_to_stop().await;
            // 만들던 AI 작업은 마저 끝낸다. 끊으면 다음에 처음부터 다시 만들어 이미지 요금이 두 번 나간다.
            // 그동안에도 요청은 계속 받는다. systemd 의 TimeoutStopSec 이 이보다 길어야 한다.
            let _ = stop.send(true);
            let all = async { while workers.join_next().await.is_some() {} };
            if tokio::time::timeout(Duration::from_secs(180), all)
                .await
                .is_err()
            {
                tracing::warn!("AI 작업을 다 못 끝내고 멈춥니다");
            }
        })
        .await?;
    Ok(())
}

/// Ctrl+C 또는 systemd·Docker 의 SIGTERM.
async fn asked_to_stop() {
    use tokio::signal::unix::{SignalKind, signal};
    match signal(SignalKind::terminate()) {
        Ok(mut term) => tokio::select! {
            _ = tokio::signal::ctrl_c() => {}
            _ = term.recv() => {}
        },
        Err(_) => {
            let _ = tokio::signal::ctrl_c().await;
        }
    }
    tracing::info!("멈추라는 신호를 받음");
}

/// 로그인 방식 만들기. Apple 은 넷이 다 있고 봉인 키(BC_STORAGE_KEY)도 있어야 켠다 — 일부만 있으면 시작을 멈춘다(설정 실수를 숨기지 않게).
fn build_accounts(cfg: &Config) -> anyhow::Result<Option<Arc<bc_api::account::Accounts>>> {
    use bc_api::account::{
        Accounts, Apple, AppleSettings, GOOGLE_JWKS, Google, Jwks, KAKAO_JWKS, Kakao, http_client,
    };
    let mut out = Accounts {
        signup_credits: cfg.signup_credits,
        ..Accounts::default()
    };
    if !cfg.google_client_ids.is_empty() {
        out.google = Some(Google {
            client_ids: cfg.google_client_ids.clone(),
            jwks: Jwks::new(GOOGLE_JWKS, http_client()?),
        });
    } else {
        tracing::warn!("BC_GOOGLE_CLIENT_IDS 가 없어 Google 로그인을 끕니다");
    }
    if !cfg.kakao_app_keys.is_empty() {
        out.kakao = Some(Kakao {
            app_keys: cfg.kakao_app_keys.clone(),
            jwks: Jwks::new(KAKAO_JWKS, http_client()?),
        });
    } else {
        tracing::warn!("BC_KAKAO_APP_KEYS 가 없어 카카오 로그인을 끕니다");
    }
    let apple = [
        &cfg.apple_client_id,
        &cfg.apple_team_id,
        &cfg.apple_key_id,
        &cfg.apple_private_key,
    ];
    match apple.iter().filter(|v| v.is_some()).count() {
        0 => tracing::warn!("BC_APPLE_* 가 없어 Apple 로그인을 끕니다"),
        4 => {
            let seal = cfg.storage_key.as_deref().ok_or_else(|| {
                anyhow::anyhow!("Apple 로그인을 켜려면 BC_STORAGE_KEY(토큰 봉인 키)가 필요해요")
            })?;
            out.apple = Some(Apple::new(
                AppleSettings {
                    client_id: cfg.apple_client_id.as_deref().unwrap_or_default(),
                    team_id: cfg.apple_team_id.as_deref().unwrap_or_default(),
                    key_id: cfg.apple_key_id.as_deref().unwrap_or_default(),
                    private_key_pem: cfg.apple_private_key.as_deref().unwrap_or_default(),
                    seal_key_b64: seal,
                    base: bc_api::account::APPLE_BASE,
                },
                http_client()?,
            )?);
        }
        _ => anyhow::bail!(
            "Apple 로그인 설정이 일부만 있어요: BC_APPLE_CLIENT_ID·TEAM_ID·KEY_ID·PRIVATE_KEY 넷 다 넣어 주세요"
        ),
    }
    Ok((out.google.is_some() || out.apple.is_some() || out.kakao.is_some()).then(|| Arc::new(out)))
}

/// 비밀번호 찾기 메일. 키·보내는 주소·봉인 키가 다 있어야 켠다 (일부만 있으면 시작을 멈춘다).
fn build_mailer(cfg: &Config) -> anyhow::Result<Option<Arc<bc_api::password::Mailer>>> {
    use base64::{Engine, engine::general_purpose::STANDARD};
    use sha2::{Digest, Sha256};
    match (&cfg.resend_api_key, &cfg.mail_from) {
        (None, None) => {
            tracing::warn!("BC_RESEND_API_KEY·BC_MAIL_FROM 이 없어 비밀번호 찾기를 끕니다");
            Ok(None)
        }
        (Some(key), Some(from)) => {
            let seal = cfg.storage_key.as_deref().ok_or_else(|| {
                anyhow::anyhow!("비밀번호 찾기를 켜려면 BC_STORAGE_KEY 가 필요해요 (번호 HMAC 키)")
            })?;
            let raw = STANDARD
                .decode(seal.trim())
                .map_err(|_| anyhow::anyhow!("BC_STORAGE_KEY 가 base64 가 아니에요"))?;
            // 봉인 키를 그대로 쓰지 않고 용도별로 갈라 쓴다.
            let code_key = Sha256::new()
                .chain_update(b"bc password reset code v1\0")
                .chain_update(&raw)
                .finalize()
                .to_vec();
            Ok(Some(Arc::new(bc_api::password::Mailer {
                api_key: key.clone(),
                from: from.clone(),
                base: bc_api::password::RESEND_BASE.into(),
                http: bc_api::account::http_client()?,
                code_key,
            })))
        }
        _ => anyhow::bail!(
            "메일 설정이 일부만 있어요: BC_RESEND_API_KEY·BC_MAIL_FROM 둘 다 넣어 주세요"
        ),
    }
}
