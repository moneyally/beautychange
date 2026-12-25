-- 0011: 분석 이벤트는 누구인지 모르게 모은다 (ADR 0047). 채운 적 없는 user_id 를 지우고,
-- 앱을 켤 때마다 새로 만드는 번호(session)로 한 번 쓰는 동안의 순서만 잇는다.
ALTER TABLE events DROP COLUMN user_id;
ALTER TABLE events ADD COLUMN session uuid;
CREATE INDEX events_name_ts ON events (name, ts);
