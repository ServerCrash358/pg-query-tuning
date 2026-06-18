-- schema.sql — a realistic "orders" table seeded with enough rows that a bad
-- query plan actually hurts. We seed 12,000,000 rows; about half are 'shipped',
-- so the slow query has to scan + sort ~6M rows, which takes ~1.7s
-- single-threaded — exactly the kind of "why is this endpoint slow?" query.
--
-- Run once:  psql "$DSN" -f schema.sql
-- (takes ~40-90s to generate and write 12M rows)

DROP TABLE IF EXISTS orders;

CREATE TABLE orders (
    id          bigserial PRIMARY KEY,
    customer_id bigint       NOT NULL,
    status      text         NOT NULL,
    amount_cents integer      NOT NULL,
    created_at  timestamptz  NOT NULL
);

-- Seed 2M rows.
--   customer_id: 1..50_000  → ~40 orders per customer on average
--   status:      a skewed mix; most orders are 'shipped', few are 'pending'
--   created_at:  spread across the last ~2 years
INSERT INTO orders (customer_id, status, amount_cents, created_at)
SELECT
    (random() * 50000)::bigint + 1,
    (ARRAY['pending','paid','shipped','shipped','shipped','cancelled'])[floor(random()*6)+1],
    (random() * 100000)::int,
    now() - (random() * interval '730 days')
FROM generate_series(1, 12000000);

-- Make the planner's statistics accurate before we benchmark.
ANALYZE orders;
