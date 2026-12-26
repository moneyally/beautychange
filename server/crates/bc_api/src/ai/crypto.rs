//! 저장 사진 암호화 + 바깥 통신 TLS.
//!
//! - 저장: 파일마다 AES-256-GCM (무작위 12바이트 nonce, 저장소 열쇠를 AAD 로 묶어 파일을 바꿔치기하면 풀리지 않음).
//!   대칭 256비트 키는 양자 컴퓨터(그로버 알고리즘)로도 128비트 안전도가 남는다.
//! - 통신: 키 교환이 양자 공격에 약한 부분이라, aws-lc-rs 로 X25519MLKEM768(하이브리드 양자내성)을 맨 앞에 둔다.
//!   rustls 0.23 aws-lc-rs 기본 제공자가 이 순서다 (시험이 확인).

use crate::storage::{BoxFut, Storage};
use aes_gcm::{
    Aes256Gcm, KeyInit, Nonce,
    aead::{Aead, Payload},
};
use base64::{Engine, engine::general_purpose::STANDARD};
use std::sync::Arc;

const MAGIC: &[u8; 4] = b"BCE1";

pub struct EncryptedStorage {
    inner: Arc<dyn Storage>,
    cipher: Aes256Gcm,
}

impl EncryptedStorage {
    /// [key_b64] = 32바이트 키의 base64 (`openssl rand -base64 32`).
    pub fn new(inner: Arc<dyn Storage>, key_b64: &str) -> anyhow::Result<Self> {
        let key = STANDARD
            .decode(key_b64.trim())
            .map_err(|_| anyhow::anyhow!("BC_STORAGE_KEY 가 base64 가 아니에요"))?;
        anyhow::ensure!(key.len() == 32, "BC_STORAGE_KEY 는 32바이트여야 해요");
        Ok(Self {
            inner,
            cipher: Aes256Gcm::new_from_slice(&key).map_err(|_| anyhow::anyhow!("키 길이"))?,
        })
    }

    fn seal(&self, key: &str, plain: &[u8]) -> anyhow::Result<Vec<u8>> {
        let mut nonce = [0u8; 12];
        getrandom::fill(&mut nonce).map_err(|e| anyhow::anyhow!("난수: {e}"))?;
        let ct = self
            .cipher
            .encrypt(
                &Nonce::from(nonce),
                Payload {
                    msg: plain,
                    aad: key.as_bytes(),
                },
            )
            .map_err(|_| anyhow::anyhow!("암호화 실패"))?;
        let mut out = Vec::with_capacity(4 + 12 + ct.len());
        out.extend_from_slice(MAGIC);
        out.extend_from_slice(&nonce);
        out.extend_from_slice(&ct);
        Ok(out)
    }

    fn open(&self, key: &str, sealed: &[u8]) -> anyhow::Result<Vec<u8>> {
        anyhow::ensure!(
            sealed.len() > 16 && &sealed[..4] == MAGIC,
            "암호화된 파일이 아니에요"
        );
        let nonce: [u8; 12] = sealed[4..16].try_into()?;
        self.cipher
            .decrypt(
                &Nonce::from(nonce),
                Payload {
                    msg: &sealed[16..],
                    aad: key.as_bytes(),
                },
            )
            .map_err(|_| anyhow::anyhow!("복호화 실패 (키가 다르거나 파일이 바뀜)"))
    }
}

impl Storage for EncryptedStorage {
    fn put<'a>(&'a self, key: &'a str, bytes: &'a [u8]) -> BoxFut<'a, anyhow::Result<()>> {
        Box::pin(async move {
            let sealed = self.seal(key, bytes)?;
            self.inner.put(key, &sealed).await
        })
    }

    fn get<'a>(&'a self, key: &'a str) -> BoxFut<'a, anyhow::Result<Option<Vec<u8>>>> {
        Box::pin(async move {
            match self.inner.get(key).await? {
                Some(b) => Ok(Some(self.open(key, &b)?)),
                None => Ok(None),
            }
        })
    }

    fn delete<'a>(&'a self, key: &'a str) -> BoxFut<'a, anyhow::Result<()>> {
        self.inner.delete(key)
    }

    fn delete_prefix<'a>(&'a self, prefix: &'a str) -> BoxFut<'a, anyhow::Result<()>> {
        self.inner.delete_prefix(prefix)
    }

    fn list<'a>(&'a self, prefix: &'a str) -> BoxFut<'a, anyhow::Result<Vec<String>>> {
        self.inner.list(prefix)
    }
}

/// 바깥(OpenAI) 통신용 TLS 설정: aws-lc-rs 제공자 = X25519MLKEM768 하이브리드 키 교환 우선.
pub fn tls_client_config() -> anyhow::Result<rustls::ClientConfig> {
    let provider = Arc::new(rustls::crypto::aws_lc_rs::default_provider());
    let mut roots = rustls::RootCertStore::empty();
    roots.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    Ok(rustls::ClientConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()?
        .with_root_certificates(roots)
        .with_no_client_auth())
}
