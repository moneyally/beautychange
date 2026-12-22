-- RevenueCat 웹훅 (ADR 0025). 크레딧 구매·환불과 PRO 상태의 원본은 스토어 → RevenueCat → 이 웹훅이다.
-- 같은 이벤트가 다시 와도(재시도·드문 중복) 한 번만 처리한다: id = RevenueCat event.id.
-- 크레딧은 원장에 transaction_id 로 한 번만 (credit_ledger.idem_key 'rc:buy:…' / 'rc:refund:…').
CREATE TABLE revenuecat_events (
    id          text PRIMARY KEY CHECK (char_length(id) BETWEEN 1 AND 200),
    type        text NOT NULL,
    user_id     uuid REFERENCES users(id),
    product_id  text,
    environment text,
    outcome     text NOT NULL,
    raw         jsonb NOT NULL,
    received_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX revenuecat_events_user ON revenuecat_events (user_id, received_at);

-- 늦게 도착한 옛 이벤트가 새 상태를 덮지 않게, 상태를 정한 이벤트의 시각을 둔다.
ALTER TABLE entitlements ADD COLUMN event_at timestamptz;
