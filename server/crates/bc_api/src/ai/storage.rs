//! 파일 저장소 (ADR 0011). 지금은 서버 디스크 폴더 하나, S3 방식 저장소로 바꿀 때 [`Storage`] 구현만 바꾼다.
//! 열쇠(key)는 `ai/{작업 id}/in_0.png` 처럼 정해진 모양만 쓴다 (밖에서 받은 이름을 경로로 쓰지 않는다).

use crate::ai::BoxFut;
use std::path::{Path, PathBuf};

/// `Arc<dyn Storage>` 로 들고 다니게 Future 를 상자에 담는다.
pub trait Storage: Send + Sync {
    fn put<'a>(&'a self, key: &'a str, bytes: &'a [u8]) -> BoxFut<'a, anyhow::Result<()>>;
    fn get<'a>(&'a self, key: &'a str) -> BoxFut<'a, anyhow::Result<Option<Vec<u8>>>>;
    /// [prefix] 아래를 모두 지운다.
    fn delete_prefix<'a>(&'a self, prefix: &'a str) -> BoxFut<'a, anyhow::Result<()>>;
}

pub struct LocalStorage {
    root: PathBuf,
}

impl LocalStorage {
    pub fn new(root: impl Into<PathBuf>) -> Self {
        Self { root: root.into() }
    }

    /// 열쇠 → 경로. `..`·절대 경로·이상한 글자는 막는다.
    fn path(&self, key: &str) -> anyhow::Result<PathBuf> {
        let ok = !key.is_empty()
            && !key.starts_with('/')
            && key.split('/').all(|p| {
                !p.is_empty()
                    && p != "."
                    && p != ".."
                    && p.chars()
                        .all(|c| c.is_ascii_alphanumeric() || "-_.".contains(c))
            });
        anyhow::ensure!(ok, "잘못된 저장소 열쇠: {key}");
        Ok(self.root.join(Path::new(key)))
    }
}

impl Storage for LocalStorage {
    fn put<'a>(&'a self, key: &'a str, bytes: &'a [u8]) -> BoxFut<'a, anyhow::Result<()>> {
        Box::pin(async move {
            let path = self.path(key)?;
            if let Some(dir) = path.parent() {
                tokio::fs::create_dir_all(dir).await?;
            }
            let tmp = path.with_extension("tmp");
            tokio::fs::write(&tmp, bytes).await?;
            tokio::fs::rename(&tmp, &path).await?;
            Ok(())
        })
    }

    fn get<'a>(&'a self, key: &'a str) -> BoxFut<'a, anyhow::Result<Option<Vec<u8>>>> {
        Box::pin(async move {
            match tokio::fs::read(self.path(key)?).await {
                Ok(b) => Ok(Some(b)),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
                Err(e) => Err(e.into()),
            }
        })
    }

    fn delete_prefix<'a>(&'a self, prefix: &'a str) -> BoxFut<'a, anyhow::Result<()>> {
        Box::pin(async move {
            let path = self.path(prefix.trim_end_matches('/'))?;
            match tokio::fs::remove_dir_all(&path).await {
                Ok(()) => Ok(()),
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(()),
                Err(e) => Err(e.into()),
            }
        })
    }
}

/// 사진 형식. 이름표(Content-Type)가 아니라 파일 머리 바이트로 판단한다.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ImageKind {
    Png,
    Jpeg,
    Webp,
}

impl ImageKind {
    pub fn sniff(b: &[u8]) -> Option<Self> {
        if b.starts_with(b"\x89PNG\r\n\x1a\n") {
            Some(Self::Png)
        } else if b.starts_with(&[0xFF, 0xD8, 0xFF]) {
            Some(Self::Jpeg)
        } else if b.len() >= 12 && &b[0..4] == b"RIFF" && &b[8..12] == b"WEBP" {
            Some(Self::Webp)
        } else {
            None
        }
    }

    pub fn ext(self) -> &'static str {
        match self {
            Self::Png => "png",
            Self::Jpeg => "jpg",
            Self::Webp => "webp",
        }
    }

    pub fn mime(self) -> &'static str {
        match self {
            Self::Png => "image/png",
            Self::Jpeg => "image/jpeg",
            Self::Webp => "image/webp",
        }
    }
}
