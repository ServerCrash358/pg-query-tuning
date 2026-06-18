-- 02_add_index.sql — the fix.
--
-- The right index for "filter by status, then sort by created_at DESC, take
-- top N" is a COMPOSITE index whose column order mirrors the query:
--
--     equality column first   → status
--     then the ORDER BY column → created_at DESC
--
-- Why this exact shape:
--   * The leading column `status` lets the index jump straight to the
--     'shipped' entries instead of scanning the whole table.
--   * Within status='shipped', rows are ALREADY stored by created_at DESC, so
--     Postgres walks the index and stops after 20 entries — NO sort step at
--     all. The expensive Sort node simply disappears from the plan.
--   * Because of LIMIT 20, it reads ~20 index entries (~24 pages), not 6M rows.
--
-- This turns O(table scan + sort of N) into O(log N + 20).
--
-- Rule of thumb — the "ESR" order: index columns go Equality, then Sort, then
-- Range. Our query is Equality(status) + Sort(created_at), giving exactly
-- (status, created_at DESC).
--
-- (If you also filtered by a specific customer, the index would extend to
--  (customer_id, status, created_at DESC) — equality cols first, sort col last.)

CREATE INDEX IF NOT EXISTS idx_orders_status_created
    ON orders (status, created_at DESC);

ANALYZE orders;
