-- 0017: AI 요금 세기 (텔레그램 소담 llm._record·costs.py 와 같은 셈).
-- 모든 AI 호출(소담·템플릿·말로 효과)의 토큰을 모델 요금으로 마이크로달러(1 = $0.000001)로 바꿔 하루씩 쌓는다.
-- 사람·사진·말은 적지 않는다 (요금·캐시 효과만 본다). 날짜는 한국 날짜.
CREATE TABLE ai_usage (
    day      date   NOT NULL,
    model    text   NOT NULL,
    purpose  text   NOT NULL,
    input    bigint NOT NULL DEFAULT 0,   -- 입력 토큰 전체 (캐시 포함)
    cached   bigint NOT NULL DEFAULT 0,   -- 그중 캐시에서 읽은 것 (값이 싸다)
    written  bigint NOT NULL DEFAULT 0,   -- 그중 캐시에 새로 쓴 것 (값이 비싸다)
    output   bigint NOT NULL DEFAULT 0,   -- 출력 토큰 (생각 포함)
    calls    integer NOT NULL DEFAULT 0,
    micro    bigint NOT NULL DEFAULT 0,
    PRIMARY KEY (day, model, purpose)
);

-- 작업 하나에 든 요금. 한 사람 하루 달러 상한을 이것으로 센다.
ALTER TABLE ai_jobs ADD COLUMN cost_micro bigint NOT NULL DEFAULT 0;
