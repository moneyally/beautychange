//! 설정은 환경 변수로만 (비밀값을 파일·저장소에 두지 않음, ADR 0012).

use std::net::SocketAddr;

#[derive(Debug, Clone)]
pub struct Config {
    pub database_url: String,
    pub listen: SocketAddr,
    pub db_max_connections: u32,
    /// 없으면 AI 경로를 끈다 (503 ai_unavailable).
    pub openai_api_key: Option<String>,
    pub openai_base_url: String,
    /// AI 사진·결과를 두는 폴더 (24시간 뒤 지움).
    pub storage_dir: String,
    pub ai_workers: usize,
    pub free_credits: i64,
    /// 이용 통계를 며칠 두나 (BC_EVENT_KEEP_DAYS, 개인정보 처리방침 제4조와 같아야 한다).
    pub event_keep_days: i32,
    /// Apple·Google·카카오 첫 가입 혜택 크레딧 (로그인마다 한 번).
    pub signup_credits: i64,
    /// 저장 사진 암호화 키 (base64 32바이트). AI 를 켜면 꼭 있어야 한다.
    pub storage_key: Option<String>,
    pub retention_hours: i32,
    /// 운영자 경로(/v1/admin/…) 토큰. 없으면 그 경로를 닫는다.
    pub admin_token: Option<String>,
    /// RevenueCat 웹훅 Authorization 헤더 값 (대시보드에 적은 것과 같게, 16자 이상). 없으면 웹훅을 닫는다.
    pub revenuecat_auth: Option<String>,
    /// RevenueCat HMAC 서명 비밀 (선택). 있으면 서명도 확인한다.
    pub revenuecat_hmac: Option<String>,
    /// 샌드박스(시험 구매)도 반영 (시험 서버만 1).
    pub revenuecat_sandbox: bool,
    /// Google 로그인에서 받아 줄 클라이언트 ID (쉼표로 여러 개: 웹·Android·iOS). 없으면 Google 로그인을 닫는다.
    pub google_client_ids: Vec<String>,
    /// Apple 로그인: 번들 ID·팀 ID·키 ID·.p8 (PEM). 넷이 다 있어야 켠다 (계정 삭제 때 연결 끊기가 되도록).
    pub apple_client_id: Option<String>,
    pub apple_team_id: Option<String>,
    pub apple_key_id: Option<String>,
    pub apple_private_key: Option<String>,
    /// 카카오 앱 키 (ID 토큰 aud 로 받아 줄 것, 쉼표로 여러 개).
    pub kakao_app_keys: Vec<String>,
    /// 비밀번호 찾기 메일 (Resend). 둘 다 있어야 켠다.
    pub resend_api_key: Option<String>,
    pub mail_from: Option<String>,
}

impl Config {
    pub fn from_env() -> anyhow::Result<Self> {
        let database_url =
            std::env::var("DATABASE_URL").map_err(|_| anyhow::anyhow!("DATABASE_URL 이 없어요"))?;
        let listen = std::env::var("BC_LISTEN")
            .unwrap_or_else(|_| "0.0.0.0:8080".into())
            .parse()?;
        let db_max_connections = std::env::var("BC_DB_MAX_CONNECTIONS")
            .ok()
            .and_then(|v| v.parse().ok())
            .unwrap_or(10);
        let env = |k: &str| std::env::var(k).ok().filter(|v| !v.trim().is_empty());
        Ok(Self {
            database_url,
            listen,
            db_max_connections,
            openai_api_key: env("OPENAI_API_KEY"),
            openai_base_url: env("OPENAI_BASE_URL")
                .unwrap_or_else(|| "https://api.openai.com".into()),
            storage_dir: env("BC_STORAGE_DIR").unwrap_or_else(|| "./data/storage".into()),
            ai_workers: env("BC_AI_WORKERS")
                .and_then(|v| v.parse().ok())
                .unwrap_or(2),
            event_keep_days: env("BC_EVENT_KEEP_DAYS")
                .and_then(|v| v.parse().ok())
                .unwrap_or(180)
                .clamp(1, 3650),
            free_credits: env("BC_FREE_CREDITS")
                .and_then(|v| v.parse().ok())
                .unwrap_or(0)
                .max(0),
            signup_credits: env("BC_SIGNUP_CREDITS")
                .and_then(|v| v.parse().ok())
                .unwrap_or(0)
                .max(0),
            storage_key: env("BC_STORAGE_KEY"),
            retention_hours: env("BC_AI_RETENTION_HOURS")
                .and_then(|v| v.parse().ok())
                .unwrap_or(24)
                .clamp(1, 24 * 30),
            admin_token: env("BC_ADMIN_TOKEN").filter(|t| t.trim().len() >= 32),
            revenuecat_auth: env("BC_REVENUECAT_AUTH").filter(|t| t.trim().len() >= 16),
            revenuecat_hmac: env("BC_REVENUECAT_HMAC"),
            revenuecat_sandbox: env("BC_REVENUECAT_SANDBOX")
                .is_some_and(|v| v == "1" || v == "true"),
            google_client_ids: env("BC_GOOGLE_CLIENT_IDS")
                .map(|v| {
                    v.split(',')
                        .map(|s| s.trim().to_string())
                        .filter(|s| !s.is_empty())
                        .collect()
                })
                .unwrap_or_default(),
            apple_client_id: env("BC_APPLE_CLIENT_ID"),
            apple_team_id: env("BC_APPLE_TEAM_ID"),
            apple_key_id: env("BC_APPLE_KEY_ID"),
            apple_private_key: env("BC_APPLE_PRIVATE_KEY"),
            kakao_app_keys: env("BC_KAKAO_APP_KEYS")
                .map(|v| {
                    v.split(',')
                        .map(|s| s.trim().to_string())
                        .filter(|s| !s.is_empty())
                        .collect()
                })
                .unwrap_or_default(),
            resend_api_key: env("BC_RESEND_API_KEY"),
            mail_from: env("BC_MAIL_FROM"),
        })
    }
}
