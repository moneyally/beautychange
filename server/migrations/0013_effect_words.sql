-- 0013: 말로 효과 만들기 하루 횟수 (ADR 0068). 적은 말은 저장하지 않는다 — 몇 번 물었는지만.
CREATE TABLE effect_word_asks (
    user_id uuid NOT NULL REFERENCES users (id) ON DELETE CASCADE,
    day date NOT NULL,
    n int NOT NULL,
    PRIMARY KEY (user_id, day)
);
