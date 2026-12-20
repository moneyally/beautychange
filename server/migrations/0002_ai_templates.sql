-- AI 템플릿 (S5 앞당김, 오너 요청 2026-12-20). ADR 0014.

-- 앱 설치 하나 = 익명 사용자 하나. 토큰은 해시만 저장한다 (원문은 앱만 가진다).
CREATE TABLE devices (
    token_hash   bytea PRIMARY KEY CHECK (octet_length(token_hash) = 32),
    user_id      uuid NOT NULL REFERENCES users(id),
    created_at   timestamptz NOT NULL DEFAULT now(),
    last_seen_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX devices_user ON devices (user_id);

-- 같은 요청을 두 번 보내도(버튼 연타·재전송) 작업·결제는 한 번.
ALTER TABLE ai_jobs ADD COLUMN client_key text;
CREATE UNIQUE INDEX ai_jobs_client_key ON ai_jobs (user_id, client_key) WHERE client_key IS NOT NULL;

-- 24시간 뒤 사진을 지운 시각. 지운 뒤에도 기록(상태·크레딧)은 남는다.
ALTER TABLE ai_jobs ADD COLUMN purged_at timestamptz;
CREATE INDEX ai_jobs_purge ON ai_jobs (expires_at) WHERE purged_at IS NULL;

-- 실제로 만든 결과 장 수 (OpenAI 가 요청보다 적게 줄 수 있다).
ALTER TABLE ai_jobs ADD COLUMN result_count integer CHECK (result_count >= 0);
