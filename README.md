# Tuning a slow PostgreSQL query with `EXPLAIN ANALYZE` + the right index

Take a top-N query from **~1.7 s to 0.36 ms** on a 12M-row table — not by
rewriting SQL, but by reading the query plan and adding the one index that
matches it. (Numbers below are **real**, measured on a local Postgres 16.)

## The query

> "Show the 20 most recently shipped orders."

```sql
SELECT id, customer_id, amount_cents, created_at
FROM orders
WHERE status = 'shipped'        -- ~6,000,000 of 12,000,000 rows match
ORDER BY created_at DESC
LIMIT 20;
```

This is the most common shape of an accidentally-slow query: **top-N over a
large, low-selectivity filter**. Half the table matches `shipped`, so the filter
doesn't help much — the cost is in *sorting millions of rows* to find the newest 20.

## Step 1 — measure with `EXPLAIN (ANALYZE, BUFFERS)`

`EXPLAIN` shows the planned strategy; `ANALYZE` actually runs it and reports real
timings; `BUFFERS` reports how many 8 KB pages were touched. Read the plan
**bottom-up** — the innermost node runs first.

### BEFORE (no helpful index) — **1,709 ms**

```
Limit  (actual time=1689.7..1689.7 rows=20)
  ->  Sort  (actual time=1687.0..1687.0 rows=20)
        Sort Key: created_at DESC
        Sort Method: top-N heapsort  Memory: 27kB
        ->  Seq Scan on orders  (actual time=0.03..1164.5 rows=6000688)
              Buffers: shared read=99314          ← ~775 MB read from disk
Execution Time: 1709.906 ms
```

What this says, bottom-up:
- **Seq Scan** reads all 12M rows and keeps the 6M `shipped` ones — `read=99314`
  pages ≈ **775 MB** of I/O.
- **Sort** orders those 6M rows by `created_at DESC` (a top-N heapsort).
- **Limit** throws away all but 20.

We did ~775 MB of work to return 20 rows. That's the smell.

## Step 2 — add the index that matches the query

```sql
CREATE INDEX idx_orders_status_created ON orders (status, created_at DESC);
```

Column order is the whole game — the **ESR rule**: **E**quality columns, then the
**S**ort column, then **R**ange columns.
- `status` first (equality) → jump straight to the `shipped` entries.
- `created_at DESC` next → those entries are *already in the order we want*.

### AFTER (same query, with index) — **0.36 ms**

```
Limit  (actual time=0.079..0.316 rows=20)
  ->  Index Scan using idx_orders_status_created on orders
        (actual time=0.078..0.311 rows=20)
        Buffers: shared read=23                  ← 24 pages, no sort
Execution Time: 0.358 ms
```

The **Sort node is gone**. The index already stores `shipped` rows newest-first,
so Postgres walks it, grabs 20 entries, and stops — touching **24 pages instead
of 99,314**.

## The result

| | Plan | Pages read | Time |
|---|------|-----------|------|
| Before | Seq Scan (6M rows) + Sort | 99,314 (~775 MB) | **1,709 ms** |
| After | Index Scan, top-20, no sort | 24 (~190 KB) | **0.36 ms** |

≈ **4,700× faster**, and ~4,000× less I/O. (With parallelism on, the "before"
was 801 ms across 3 workers — still slow, and still doing the same wasteful
scan+sort; the index wins regardless.)

## Why this is the right fix, not a hack

- **No SQL rewrite** — the application query is unchanged.
- **The index removes the sort**, which was the real cost. A plain index on
  `status` alone would still have to sort; a plain index on `created_at` alone
  would have to scan-and-filter. Only the *composite, correctly-ordered* index
  eliminates both the scan and the sort.
- It generalises: any "filter by X, newest first, limit N" query wants
  `(X, timestamp DESC)`. Add a `customer_id` filter and it becomes
  `(customer_id, status, created_at DESC)` — equality columns first, sort last.

## Reproduce it

```bash
# Any Postgres; e.g. a throwaway container:
docker run -d --name pg -e POSTGRES_PASSWORD=pw -e POSTGRES_USER=pg -e POSTGRES_DB=tune -p 5560:5432 postgres:16

./run.sh "postgresql://pg:pw@localhost:5560/tune"
# → seeds 12M rows, prints the slow plan, adds the index, prints the fast plan
```

| File | Role |
|------|------|
| `schema.sql` | creates + seeds the 12M-row `orders` table |
| `01_slow_query.sql` | the slow query under `EXPLAIN (ANALYZE, BUFFERS)` |
| `02_add_index.sql` | the composite index + the ESR reasoning |
| `run.sh` | runs the whole before/after story end to end |

> Absolute times scale with your hardware and table size; the **shape** of the
> win — Seq Scan + Sort of millions of rows → Index Scan of ~20 — is what
> transfers to production, where this routinely turns multi-second endpoints
> into sub-millisecond ones.
