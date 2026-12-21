-- AI 결과 신고 (ADR 0022). Google Play AI 생성 콘텐츠 정책: 앱을 나가지 않고 불쾌한 결과를 신고할 수 있어야 한다.
-- 신고한 결과는 그 사용자에게 다시 내주지 않는다. 운영자는 이유·템플릿·메모로 검토한다 (사진은 24시간 보관 약속대로 지워진다).
CREATE TABLE ai_reports (
    id          uuid PRIMARY KEY DEFAULT uuidv7(),
    job_id      uuid NOT NULL REFERENCES ai_jobs(id),
    user_id     uuid NOT NULL REFERENCES users(id),
    result_n    integer NOT NULL CHECK (result_n >= 0),
    reason      text NOT NULL CHECK (reason IN ('sexual', 'violent', 'hateful', 'minor', 'likeness', 'other')),
    note        text CHECK (char_length(note) <= 500),
    template    text NOT NULL,
    status      text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewed', 'actioned', 'dismissed')),
    created_at  timestamptz NOT NULL DEFAULT now(),
    reviewed_at timestamptz,
    UNIQUE (job_id, result_n, user_id)
);
CREATE INDEX ai_reports_open ON ai_reports (created_at) WHERE status = 'open';
