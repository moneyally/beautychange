-- 0010: 올해 15살이 되는 사람부터 쓴다 (ADR 0044). 보호자 동의를 받는 길이 없어 그 칸도 지운다 (채운 적 없음).
ALTER TABLE users DROP COLUMN guardian_consent_at;
