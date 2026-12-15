# Load log

How the Instacart CSV files were loaded into PostgreSQL, and the evidence that the load is complete.
Scripts: `sql/01_schema.sql` (tables and rules), `sql/02_load.sql` (load). Guide: Chapter 4 learning PDF.

## Environment
- PostgreSQL 19.0 on Windows 11, database `instacart` (UTF8), client psql 19.0 in Windows PowerShell.
- Source: the six CSV files in `data/raw/` (UTF-8, unchanged since extraction; see `docs/DATASET_INVENTORY.md`).

## Method
1. `\copy` each file into an all-TEXT, UNLOGGED `staging` table (`FORMAT csv, HEADER true, ENCODING 'UTF8'`).
2. In one transaction: `TRUNCATE` the six `core` tables, then `INSERT … SELECT` with type casts, parents first.
   `core.customers` is derived with `SELECT DISTINCT user_id`. Prior and train rows are combined with
   `UNION ALL` and a `source` column. For `core.order_products`, the primary key and both foreign keys are
   dropped before the insert and added back in the same transaction (one check over all rows instead of row by row).
3. Row counts are compared with the counts measured on the CSV files before loading.
4. `ANALYZE` on all core tables; the staging schema is dropped.

## Production run (2026-12-10)

| Table | Rows loaded | Expected (CSV count) | Status |
|---|---:|---:|---|
| departments | 21 | 21 | OK |
| aisles | 134 | 134 | OK |
| products | 49,688 | 49,688 | OK |
| customers (derived) | 206,209 | 206,209 | OK |
| orders | 3,421,083 | 3,421,083 | OK |
| order_products (prior + train) | 33,819,106 | 33,819,106 | OK |
| **Total** | **37,496,241** | | |

The transaction committed, `ANALYZE` completed, and the staging tables were removed. All primary keys,
foreign keys, UNIQUE and CHECK rules from `01_schema.sql` are active on the loaded data. Because every
row passed them, the load also confirms: no duplicate order or (order, product) keys, no orphan rows,
all values inside their ranges (day 0–6, hour 0–23, days 0–30), and empty `days_since_prior_order`
exactly on each customer's first order.

## Issues and fixes
| Run | Result | Cause | Fix |
|---|---|---|---|
| 1 | Stopped at `COPY products, line 33111`: *character with byte sequence 0x9d in encoding "WIN1252" has no equivalent in encoding "UTF8"* | psql in PowerShell assumed the terminal encoding (WIN1252); the file is UTF-8 (product 33110: `9” Ultra Strong Designer Paper Plates`) | Added `ENCODING 'UTF8'` to every `\copy`. The error came before the transaction, so `core` was not changed |
| 2 | Success, all counts OK | | |

## Performance (test server, same PostgreSQL 19 version and data)
- Whole script: about 2–3 minutes (125–172 s over three runs).
- `\copy` of `order_products__prior.csv` (32.4M rows): 9–12 s.
- `order_products` insert with constraints active: 3 min 33 s; with constraints added after the insert:
  about 1 min insert + 15–30 s to add them back.
- Database size after the load: about 2.7 GB (`order_products` about 2.4 GB including its primary-key index).

Note: the totals row (37,496,241) includes the derived customers table. The six source files hold
37,290,032 data rows (customers is not a file).
