-- 0009: 견본 사진 (ADR 0043). 필터·카메라 카드에 쓰는 공개 사진. 사용자 사진은 여기 넣지 않는다.
-- 파일은 서버 디스크 `media/{sha256}.webp`, 이 표는 어디에 쓰는지와 출처·허락만.
CREATE TABLE samples (
    id         text PRIMARY KEY CHECK (id ~ '^[a-z0-9_]{1,60}$'),
    sha256     text NOT NULL CHECK (sha256 ~ '^[0-9a-f]{64}$'),
    width      integer NOT NULL CHECK (width BETWEEN 1 AND 2048),
    height     integer NOT NULL CHECK (height BETWEEN 1 AND 2048),
    -- 어울리는 필터 분류 (portrait, food, …). 앱이 모르는 분류는 앱이 무시한다.
    tags       text[] NOT NULL DEFAULT '{}',
    -- 이 필터엔 꼭 이 사진 (필터 id).
    filters    text[] NOT NULL DEFAULT '{}',
    -- 같은 사람이면 같은 값. 한 화면에 같은 얼굴이 두 번 나오지 않게 앱이 쓴다. 얼굴이 없으면 null.
    person     text CHECK (person ~ '^[a-z0-9_]{1,60}$'),
    license    text NOT NULL CHECK (license IN ('cc0', 'own')),
    source_url text,
    author     text,
    sort       integer NOT NULL DEFAULT 0,
    updated_at timestamptz NOT NULL DEFAULT now(),
    -- 남의 사진이면 어디서 왔는지 꼭 남긴다.
    CHECK (license = 'own' OR source_url LIKE 'https://%')
);
CREATE INDEX samples_sha ON samples (sha256);

-- 콘텐츠 팩 표(ADR 0011)는 쓰는 코드가 없었다. 0043 으로 방향이 바뀌어 지운다.
DROP TABLE content_packs;
