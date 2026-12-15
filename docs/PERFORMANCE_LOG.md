# Performance log (Chapter 6)

How the indexes were chosen: six typical queries from the business questions (`sql/04_performance_tests.sql`)
were measured with `EXPLAIN (ANALYZE, BUFFERS)` before and after `sql/04_indexes.sql`.
Times are the second (warm) run of each query. They depend on the computer; the plan and the number of
pages read (buffers, 1 page = 8 kB) are the reliable comparison.

## Test environment
- PostgreSQL 19.0 test server, default settings (`work_mem` 4 MB, `shared_buffers` 128 MB, 2 parallel workers)
- Windows 11, 8 logical CPUs, 31.5 GB RAM; full data (33,819,106 order_products rows, table size 1,683 MB)
- Date: 2026-12-10

## Indexes that already existed
Constraints from `01_schema.sql` already created 9 indexes. The important ones for analysis:

| Index | Columns | Size | Serves |
|---|---|---:|---|
| `order_products_pk` | (order_id, product_id) | 724 MB | Items of one order |
| `orders_pkey` | (order_id) | 94 MB | One order; joins from order_products |
| `orders_user_order_number_uq` | (user_id, order_number) | 73 MB | All orders of one customer |

Missing: a way to find the rows of **one product** in `order_products` (the primary key starts with order_id).

## Design decision: one-column or two-column index?
Both were built and measured on the test server:

| Design | Build time | Size | B1 | B2 | B3 |
|---|---:|---:|---:|---:|---:|
| No index (baseline) | | | 430 ms | 799 ms | 437 ms |
| `(product_id)` | 8.3 s | 227 MB | 71 ms | 1,051 ms | 68 ms |
| `(product_id, order_id)` | 13.3 s | 724 MB | **1.5 ms** | **420 ms** | **4.6 ms** |

- The one-column index is 3× smaller because B-tree deduplication stores each repeated product_id once.
- But it still has to visit the table for every row (Bitmap Heap Scan). For Banana (491,291 rows) that was
  **slower** than reading the whole table.
- The two-column index contains every column these queries need, so PostgreSQL answers from the index alone
  (`Index Only Scan`, `Heap Fetches: 0`).
- **Decision:** `order_products_product_order_idx ON core.order_products (product_id, order_id)`.
  Cost: 724 MB disk and about 14 s to build. Accepted: product queries are the core of business questions
  2, 5 and the product page of the report.

## Before / after (final script)

| ID | Query | Before | After | Plan change |
|---|---|---:|---:|---|
| B1 | Weekday profile of one typical product (985 rows) | 430 ms | 2.1 ms | Parallel Seq Scan of 33.8M rows → Index Only Scan; pages read 219,360 → 4,011 |
| B2 | Same for the most popular product, Banana (491,291 rows) | 799 ms | 494 ms | Index Only Scan for the product; the join with all 3.4M orders remains the main cost |
| B3 | Products bought together with one product | 437 ms | 5.9 ms | Seq Scan → two Index Only Scans |
| B4 | Order history of one customer | 0.04 ms | 0.04 ms | No change: already used `orders_user_order_number_uq` |
| B5 | Items per department (all rows) | 1,724 ms | 1,860 ms | No change: reads every row; difference is normal variation |
| B6 | Check C09, window function over all rows | 18.3 s | 18.2 s | No change: sorts 33.8M rows |

## Confirmation run on the project server
The same steps were run on the project's own server (PostgreSQL 19.0, `localhost:5432`, same computer) on
2026-12-10: `04_performance_tests.sql` → `04_indexes.sql` → `04_performance_tests.sql`.
Raw output: `reports/performance/before.txt` and `after.txt`. Times are run 2 of each query.

| ID | Before | After | Pages read (run 2) | Plan after |
|---|---:|---:|---|---|
| B1 | 1,089.7 ms | 2.6 ms | 219,362 → 4,011 | Index Only Scan on the new index, `Heap Fetches: 0` |
| B2 | 1,439.4 ms | 653.0 ms | 237,214 → 57,261 | Parallel Index Only Scan; the join with all orders remains |
| B3 | 929.0 ms | 6.9 ms | 219,430 → 4,121 | Two Index Only Scans |
| B4 | 0.044 ms | 0.042 ms | unchanged | Unchanged (existing index) |
| B5 | 2,641.7 ms | 2,980.4 ms | unchanged | Unchanged: Parallel Seq Scan of all rows |
| B6 | 22.4 s | 22.7 s | unchanged | Unchanged: full sort of all rows |

- The plans and the page counts are the same as on the test server; B1 even reads exactly the same 4,011 pages.
- The "before" times are higher than on the test server because most pages were read from disk
  (`read=` in the buffers lines) instead of from memory. That is why pages read is the fairer comparison.
- B5 and B6 differ by a few percent between runs: normal variation, not an effect of the index.

## Memory setting tested and rejected
B6 sorts on disk (`external merge`, about 265 MB per worker). Raising `work_mem` for the session was tested:

| work_mem | B6 time | What changed |
|---|---:|---|
| 4 MB (default) | 18.3 s | Parallel sort in 3 processes, each spills to disk |
| 64 MB | 23.2 s | Planner chose one non-parallel sort, 794 MB on disk |
| 256 MB | 22.0 s | Same, still 794 MB on disk |
| 1 GB | 21.9 s | Same, still 794 MB on disk |

**Decision:** keep the default. More memory made the planner choose a slower plan, and B6 is a one-off full
check, not a dashboard query. Lesson: measure before tuning.

## Usage check
After the tests, `pg_stat_user_indexes` showed `order_products_product_order_idx` with 10 scans (the
B1–B3 runs). `aisles_aisle_key` and `departments_department_key` had 0 scans; they exist to enforce
UNIQUE names, not for speed, so they stay.

## Order of scripts after a reload
`01_schema.sql` drops schema core, including all indexes. After a reload run:
`01_schema.sql` → `02_load.sql` → `03_quality_checks.sql` → `04_indexes.sql`.
The index is created **after** loading on purpose: it is then built once, in one sorted pass, instead of being updated for each of the 33.8 million inserted rows (usual practice; not timed here).
