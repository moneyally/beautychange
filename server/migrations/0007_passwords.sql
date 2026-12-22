-- 0007: 이메일+비밀번호 로그인 (ADR 0027). 로그인 이름은 identities(provider='password', subject=이메일).

-- Argon2id PHC 문자열만 둔다 ($argon2id$v=19$m=19456,t=2,p=1$소금$해시). 원래 비밀번호는 어디에도 없다.
CREATE TABLE passwords (
    user_id    uuid PRIMARY KEY REFERENCES users(id),
    hash       text NOT NULL CHECK (hash LIKE '$argon2id$%'),
    updated_at timestamptz NOT NULL DEFAULT now()
);

-- 틀린 로그인 시도 (이메일·기기별로 세어 잠깐 잠근다). 하루 지나면 지운다.
CREATE TABLE login_failures (
    key text NOT NULL,
    at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX login_failures_key_at ON login_failures (key, at);

-- 비밀번호 찾기 번호. 이메일마다 한 줄(새 번호가 옛 번호를 덮는다), 번호는 HMAC 만.
CREATE TABLE password_resets (
    email      text PRIMARY KEY,
    code_mac   bytea NOT NULL CHECK (octet_length(code_mac) = 32),
    tries      integer NOT NULL DEFAULT 0,
    sent_at    timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL
);
