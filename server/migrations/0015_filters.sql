-- 0015: 서버로 내는 필터 (ADR 0071). 앱 업데이트 없이 새 필터를 낸다.
-- 색표 PNG 는 서버 디스크 `luts/{sha256}.png`, 이 표는 목록 판(버전마다 한 줄, 지우지 않는다).
CREATE TABLE filter_manifests (
    version    bigint PRIMARY KEY CHECK (version > 0),
    body       jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);
