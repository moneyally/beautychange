-- 0006: 로그인 식별값을 users 에서 떼어 identities 로 (ADR 0027).
-- 계정(users) 하나에 로그인 방법 여러 개를 붙일 수 있고, 새 방법을 더해도 users 를 안 바꾼다.
-- 회원가입 = 처음 로그인 (식별값이 없으면 이 기기의 익명 사용자가 그대로 계정이 된다).

CREATE TABLE identities (
    provider      text NOT NULL CHECK (provider IN ('apple', 'google', 'kakao', 'password')),
    -- 회사가 준 사용자 번호(sub). password 만 로그인 이름 = 이메일(소문자).
    subject       text NOT NULL CHECK (length(subject) BETWEEN 1 AND 255),
    user_id       uuid NOT NULL REFERENCES users(id),
    created_at    timestamptz NOT NULL DEFAULT now(),
    last_login_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (provider, subject),
    -- 한 계정에 같은 회사 로그인은 하나.
    UNIQUE (user_id, provider)
);

INSERT INTO identities (provider, subject, user_id)
SELECT 'apple', apple_sub, id FROM users WHERE apple_sub IS NOT NULL AND deleted_at IS NULL;
INSERT INTO identities (provider, subject, user_id)
SELECT 'google', google_sub, id FROM users WHERE google_sub IS NOT NULL AND deleted_at IS NULL;

ALTER TABLE users DROP COLUMN apple_sub;
ALTER TABLE users DROP COLUMN google_sub;
