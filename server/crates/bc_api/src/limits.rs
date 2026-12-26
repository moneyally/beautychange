//! 한 사람이 서버를 붙잡지 못하게 하는 문들 (ADR 0070). 모두 메모리에만 있고 다시 켜면 비워진다 —
//! 주소(IP)는 여기서 잠깐 세는 데만 쓰고 디스크·기록에 남기지 않는다.

use crate::error::ApiError;
use axum::http::HeaderMap;
use std::{
    collections::HashMap,
    net::IpAddr,
    sync::Mutex,
    time::{Duration, Instant},
};
use tokio::sync::{Semaphore, SemaphorePermit};

/// 기억하는 열쇠가 이보다 많아지면 끝난 창부터 비운다 (메모리 상한).
const KEYS_MAX: usize = 50_000;

/// 열쇠마다 [per] 동안 [max] 번.
pub struct Window {
    per: Duration,
    max: usize,
    used: Mutex<HashMap<String, (Instant, usize)>>,
}

impl Window {
    pub fn new(max: usize, per: Duration) -> Self {
        Self {
            per,
            max,
            used: Mutex::default(),
        }
    }

    /// [n] 만큼 쓴다. 넘으면 쓰지 않고 false.
    pub fn take(&self, key: &str, n: usize) -> bool {
        let mut used = self.used.lock().unwrap_or_else(|e| e.into_inner());
        if used.len() >= KEYS_MAX && !used.contains_key(key) {
            used.retain(|_, (at, _)| at.elapsed() < self.per);
            if used.len() >= KEYS_MAX {
                return false;
            }
        }
        let slot = used
            .entry(key.to_owned())
            .or_insert_with(|| (Instant::now(), 0));
        if slot.0.elapsed() >= self.per {
            *slot = (Instant::now(), 0);
        }
        if slot.1 + n > self.max {
            return false;
        }
        slot.1 += n;
        true
    }
}

const MINUTE: Duration = Duration::from_secs(60);
const HOUR: Duration = Duration::from_secs(3600);
const DAY: Duration = Duration::from_secs(24 * 3600);

pub struct Limits {
    /// 새 기기 만들기 (주소마다). 통신사는 여러 사람이 한 주소를 같이 써서 넉넉하게.
    pub devices: Window,
    /// 분석 이벤트 (주소마다 1분, 서버 전체 1분).
    pub events: Window,
    pub events_all: Window,
    /// 비밀번호 찾기 요청 (이메일마다 하루, 주소마다 한 시간)과 실제로 보낸 메일 (서버 전체 하루).
    pub mails: Window,
    pub mails_from: Window,
    pub mails_all: Window,
    /// 사진 올리기를 한 번에 받는 수. 한 요청이 메모리 31MB 까지 쓴다.
    uploads: Semaphore,
    /// 비밀번호 해시를 한 번에 돌리는 수. 하나에 19MB 를 쓴다.
    hashes: Semaphore,
}

impl Default for Limits {
    fn default() -> Self {
        Self {
            devices: Window::new(60, HOUR),
            events: Window::new(600, MINUTE),
            events_all: Window::new(crate::events::PER_MINUTE, MINUTE),
            mails: Window::new(20, DAY),
            mails_from: Window::new(20, HOUR),
            mails_all: Window::new(2000, DAY),
            uploads: Semaphore::new(4),
            hashes: Semaphore::new(3),
        }
    }
}

impl Limits {
    /// 자리가 안 나면 '잠깐 뒤에 다시'.
    pub async fn upload(&self) -> Result<SemaphorePermit<'_>, ApiError> {
        wait(&self.uploads, Duration::from_secs(15), ApiError::AiBusy).await
    }

    pub async fn hash(&self) -> Result<SemaphorePermit<'_>, ApiError> {
        wait(
            &self.hashes,
            Duration::from_secs(5),
            ApiError::TooManyAttempts,
        )
        .await
    }
}

async fn wait(
    s: &Semaphore,
    at_most: Duration,
    busy: ApiError,
) -> Result<SemaphorePermit<'_>, ApiError> {
    match tokio::time::timeout(at_most, s.acquire()).await {
        Ok(Ok(p)) => Ok(p),
        _ => Err(busy),
    }
}

/// 요청한 쪽 주소. 서버는 127.0.0.1 만 듣고 Caddy 가 앞에 서서 `X-Forwarded-For` 를 새로 적는다
/// (믿는 프록시를 따로 정하지 않으면 손님이 보낸 값은 버린다). 그래서 맨 뒤 값만 본다.
/// 머리글이 없으면(시험·직접 부름) None → 주소 상한은 건너뛴다.
pub fn address(headers: &HeaderMap) -> Option<String> {
    let ip: IpAddr = headers
        .get_all("x-forwarded-for")
        .iter()
        .next_back()?
        .to_str()
        .ok()?
        .rsplit(',')
        .next()?
        .trim()
        .parse()
        .ok()?;
    Some(match ip.to_canonical() {
        IpAddr::V4(v) => v.to_string(),
        // 집 하나가 /64 를 통째로 받는다.
        IpAddr::V6(v) => format!("{:x?}", &v.segments()[..4]),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn 창_안에서는_정한_만큼만_되고_열쇠마다_따로_센다() {
        let w = Window::new(3, Duration::from_millis(40));
        assert!(w.take("a", 2) && w.take("a", 1) && !w.take("a", 1));
        assert!(w.take("b", 3));
        std::thread::sleep(Duration::from_millis(50));
        assert!(w.take("a", 3) && !w.take("a", 1));
    }

    #[test]
    fn 주소는_프록시가_적은_맨_뒤_값이고_ipv6_은_집_단위다() {
        let at = |v: &str| {
            let mut h = HeaderMap::new();
            h.insert("x-forwarded-for", v.parse().unwrap());
            address(&h)
        };
        assert_eq!(at("1.1.1.1, 203.0.113.9").as_deref(), Some("203.0.113.9"));
        assert_eq!(at("2001:db8:1:2::5"), at("2001:db8:1:2:ffff::9"));
        assert_ne!(at("2001:db8:1:2::5"), at("2001:db8:1:3::5"));
        assert_eq!(at("::ffff:203.0.113.9"), at("203.0.113.9"));
        assert_eq!(at("hello"), None);
        assert_eq!(address(&HeaderMap::new()), None);
    }
}
