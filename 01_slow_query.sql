-- 01_slow_query.sql — the query BEFORE tuning.
--
-- Business question: "show the 20 most recently shipped orders" (e.g. an ops
-- dashboard). This is a classic TOP-N OVER A LARGE FILTERED SET — the single
-- most common shape of accidentally-slow query: filter on a low-selectivity
-- column (half the table is 'shipped'), sort the survivors by time, take 20.
--
-- With no helpful index, Postgres must:
--   1. Sequentially scan ALL 12,000,000 rows                         (Seq Scan)
--   2. Keep the ~6,000,000 with status = 'shipped'                   (Filter)
--   3. Sort 6M rows by created_at DESC to find the newest            (Sort)
--   4. Return only the first 20                                      (Limit)
--
-- It reads ~775 MB of heap and sorts millions of rows just to return 20.
--
-- We force single-threaded execution here so the number reflects a modest
-- instance (and isn't masked by your CPU core count). EXPLAIN (ANALYZE,
-- BUFFERS) actually RUNS it and reports real timings + pages touched. Read it
-- bottom-up; "Buffers: read=N" is 8 KB pages read — the cost that matters.

SET max_parallel_workers_per_gather = 0;   -- show the honest single-core cost

EXPLAIN (ANALYZE, BUFFERS)
SELECT id, customer_id, amount_cents, created_at
FROM orders
WHERE status = 'shipped'
ORDER BY created_at DESC
LIMIT 20;
