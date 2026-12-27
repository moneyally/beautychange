-- 0016: 소담 (AI 에이전트, ADR 0075). 소담이 적은 '지금 하는 일' 한 줄들·글 답·그릴지를 작업에 붙인다.
-- 사진과 같이 보관 시간(24시간)이 지나면 지운다 (purge 가 agent 를 NULL 로).
ALTER TABLE ai_jobs ADD COLUMN agent jsonb;
