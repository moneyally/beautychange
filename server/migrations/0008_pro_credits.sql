-- 0008: PRO 기간 크레딧 (ADR 0030). 구독 중이면 기간마다 크레딧을 넣고, 기간이 끝나면 안 쓴 것만 거둔다 (이월 없음).

-- 지금 PRO 를 준 스토어 상품 (pro_weekly · pro_monthly · pro_yearly · pro_lifetime). 기간 길이·크레딧 수를 여기서 정한다.
-- PRODUCT_CHANGE 이벤트는 다음 갱신부터 적용이라 이 칸을 바꾸지 않는다 (RevenueCat 문서).
ALTER TABLE entitlements ADD COLUMN plan text;

-- 사용자마다 크레딧을 준 기간. 지급(+)과 소멸(−)은 원장에 있고, 이 표는 '언제부터 언제까지 몇 개'만.
CREATE TABLE pro_credit_periods (
    user_id      uuid NOT NULL REFERENCES users(id),
    period_start timestamptz NOT NULL,
    period_end   timestamptz NOT NULL CHECK (period_end > period_start),
    plan         text NOT NULL,
    granted      bigint NOT NULL CHECK (granted >= 0),
    -- 기간이 끝나 안 쓴 크레딧을 거뒀으면 true (환불·계정 삭제·계정 합치기로 일찍 닫힐 수도 있다).
    closed       boolean NOT NULL DEFAULT false,
    PRIMARY KEY (user_id, period_start)
);
-- 사람마다 열린 기간은 하나뿐 (두 번 지급 막기).
CREATE UNIQUE INDEX pro_credit_periods_one_open ON pro_credit_periods (user_id) WHERE NOT closed;
