-- 0014: 감사(2026-12-26)에서 나온 것 막기. ADR 0070.

-- 익명 사용자를 계정에 합친 뒤에도 예전 번호로 오는 결제·환불 소식을 그 계정에 붙인다.
ALTER TABLE users ADD COLUMN merged_into uuid REFERENCES users(id);
-- 이미 합친 사람들: 합칠 때 남긴 원장 두 줄(merge:<예전 번호>:in)이 누구에게 갔는지 말해 준다.
UPDATE users u SET merged_into = l.user_id
  FROM credit_ledger l
 WHERE l.idem_key = 'merge:' || u.id || ':in' AND u.deleted_at IS NOT NULL;

-- 이메일 주인임을 메일 번호로 확인한 때 (비밀번호 찾기). 확인 전에 붙은 다른 로그인은 그때 뗀다.
ALTER TABLE identities ADD COLUMN verified_at timestamptz;

-- 사람·템플릿으로 찾는 곳들.
CREATE INDEX ai_jobs_user ON ai_jobs (user_id, created_at);
CREATE INDEX ai_jobs_done ON ai_jobs (created_at) WHERE status = 'done';
CREATE INDEX effect_word_asks_day ON effect_word_asks (day);

-- 사진을 지운 작업의 '적은 말'도 같이 지운다 (앞으로는 지울 때 함께).
UPDATE ai_jobs SET payload = payload - 'prompt' WHERE purged_at IS NOT NULL AND payload ? 'prompt';
