-- 0005: 계정 (Apple·Google 로그인, 계정 삭제). ADR 0026.

-- Apple 연결 끊기(계정 삭제 때 /auth/revoke)에 쓰는 refresh token. AES-256-GCM 으로 봉인한 값만 둔다.
CREATE TABLE apple_tokens (
    user_id    uuid PRIMARY KEY REFERENCES users(id),
    sealed     bytea NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 밖으로 보낼 일의 재시도 기록 (Apple 연결 끊기가 잠깐 실패해도 다시 보낸다).
ALTER TABLE outbox ADD COLUMN attempts integer NOT NULL DEFAULT 0;
ALTER TABLE outbox ADD COLUMN next_at timestamptz NOT NULL DEFAULT now();
ALTER TABLE outbox ADD COLUMN last_error text;
CREATE INDEX outbox_due ON outbox (topic, next_at) WHERE sent_at IS NULL;
