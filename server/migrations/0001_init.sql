-- 0001: 첫 표 (docs/architecture/PLATFORM.md 3.1, ADR 0008·0009)
-- 규칙: ID = uuidv7() (PostgreSQL 18), 시간 = timestamptz UTC, 돈·크레딧 = 정수 원장, 지우기 = deleted_at 표시.
-- 이 파일은 한 번 적용되면 고치지 않는다. 바꿀 땐 0002_… 새 파일.

CREATE TABLE users (
    id                  uuid PRIMARY KEY DEFAULT uuidv7(),
    apple_sub           text UNIQUE,
    google_sub          text UNIQUE,
    birth_year          integer CHECK (birth_year BETWEEN 1900 AND 2100),
    guardian_consent_at timestamptz,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now(),
    deleted_at          timestamptz
);

-- PRO 상태의 원본은 RevenueCat 웹훅 (앱이 혼자 판단하지 않음)
CREATE TABLE entitlements (
    user_id    uuid NOT NULL REFERENCES users(id),
    product    text NOT NULL,
    status     text NOT NULL CHECK (status IN ('active', 'grace', 'expired', 'refunded', 'paused')),
    expires_at timestamptz,
    source     text NOT NULL DEFAULT 'revenuecat',
    raw        jsonb,
    updated_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, product)
);

-- 크레딧 = 원장. 잔액 = SUM(delta). 같은 결제·환불·차감은 idem_key 로 한 번만.
CREATE TABLE credit_ledger (
    id         uuid PRIMARY KEY DEFAULT uuidv7(),
    user_id    uuid NOT NULL REFERENCES users(id),
    delta      bigint NOT NULL CHECK (delta <> 0),
    reason     text NOT NULL,
    job_id     uuid,
    idem_key   text NOT NULL UNIQUE,
    created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX credit_ledger_user ON credit_ledger (user_id, created_at);

-- AI 작업 줄 (ADR 0008: FOR UPDATE SKIP LOCKED + 임대). 사진은 열쇠만, 파일은 저장소에서 24시간 뒤 삭제.
CREATE TABLE ai_jobs (
    id          uuid PRIMARY KEY DEFAULT uuidv7(),
    user_id     uuid REFERENCES users(id),
    kind        text NOT NULL,
    status      text NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'running', 'done', 'failed')),
    payload     jsonb NOT NULL DEFAULT '{}'::jsonb,
    input_key   text,
    output_key  text,
    credits     bigint NOT NULL DEFAULT 0 CHECK (credits >= 0),
    run_after   timestamptz NOT NULL DEFAULT now(),
    lease_until timestamptz,
    attempts    integer NOT NULL DEFAULT 0,
    max_attempts integer NOT NULL DEFAULT 3,
    error       text,
    expires_at  timestamptz NOT NULL DEFAULT now() + interval '24 hours',
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now()
);
-- 꺼낼 때 보는 줄만 (대기 중이거나 임대가 끝난 실행 중)
CREATE INDEX ai_jobs_ready ON ai_jobs (run_after) WHERE status IN ('queued', 'running');

-- 콘텐츠 팩 (ADR 0011): 필터·스티커·템플릿·모델 파일
CREATE TABLE content_packs (
    id           uuid PRIMARY KEY DEFAULT uuidv7(),
    kind         text NOT NULL CHECK (kind IN ('filter', 'sticker', 'template', 'model')),
    slug         text NOT NULL,
    version      integer NOT NULL CHECK (version > 0),
    sha256       text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    url          text NOT NULL,
    min_app      text NOT NULL DEFAULT '0.0.0',
    published_at timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now(),
    UNIQUE (kind, slug, version)
);

CREATE TABLE remote_config (
    key        text PRIMARY KEY,
    value      jsonb NOT NULL,
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 밖으로 보낼 일 (같은 트랜잭션에서 쓰고 일꾼이 보냄)
CREATE TABLE outbox (
    id         uuid PRIMARY KEY DEFAULT uuidv7(),
    topic      text NOT NULL,
    payload    jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    sent_at    timestamptz
);
CREATE INDEX outbox_unsent ON outbox (created_at) WHERE sent_at IS NULL;

-- 분석 이벤트: 날짜로 나눔 (커지면 ClickHouse 로). 사진·얼굴·경로는 넣지 않음.
CREATE TABLE events (
    user_id uuid,
    name    text NOT NULL,
    props   jsonb NOT NULL DEFAULT '{}'::jsonb,
    ts      timestamptz NOT NULL DEFAULT now()
) PARTITION BY RANGE (ts);
CREATE TABLE events_default PARTITION OF events DEFAULT;
