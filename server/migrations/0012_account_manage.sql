-- 0012: 로그인한 기기 목록과 기기 하나 끊기 (ADR 0058).
-- 토큰 해시는 밖으로 내보내지 않으므로 화면에서 고를 번호를 따로 둔다. 기기 이름·모델은 받지 않는다(종류만).
ALTER TABLE devices ADD COLUMN id uuid NOT NULL DEFAULT uuidv7();
ALTER TABLE devices ADD CONSTRAINT devices_id UNIQUE (id);
ALTER TABLE devices ADD COLUMN platform text CHECK (platform IN ('ios', 'android'));
