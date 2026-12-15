/* =====================================================================
   04_indexes.sql  |  Instacart portfolio, Chapter 6: Indexing
   ---------------------------------------------------------------------
   Adds the one index the analysis needs, then refreshes statistics.
   Every choice below was measured with sql/04_performance_tests.sql
   (before/after results in docs/PERFORMANCE_LOG.md).

   Indexes that ALREADY exist (created by constraints in 01_schema.sql):
     orders_pkey                       (order_id)
     orders_user_order_number_uq       (user_id, order_number)  -> customer lookups
     order_products_pk                 (order_id, product_id)   -> items of an order
     products_pkey, customers_pkey, aisles_pkey, departments_pkey,
     aisles_aisle_key, departments_department_key

   Missing: a way to find the rows of ONE PRODUCT in order_products.
   order_products_pk starts with order_id, so it cannot be searched by
   product_id (like a phone book sorted by surname cannot find a first name).

   Not added on purpose:
     products (aisle_id), products (department_id): the table has only
     49,688 rows; reading all of it takes a few milliseconds.

   Run from the project folder (takes about 15 to 60 seconds):
     psql -U postgres -h localhost -d instacart -f sql/04_indexes.sql
   Safe to run again: IF NOT EXISTS skips an index that already exists.
   ===================================================================== */

\set ON_ERROR_STOP on
\timing on

-- ---------------------------------------------------------------------
-- 1. Product lookups: product page, bought-together pairs, reorder rate
--    per product. Two columns so the query can be answered from the
--    index alone (Index Only Scan) without reading the 1.7 GB table.
-- ---------------------------------------------------------------------
CREATE INDEX IF NOT EXISTS order_products_product_order_idx
    ON core.order_products (product_id, order_id);

COMMENT ON INDEX core.order_products_product_order_idx IS
  'Orders of one product; (product_id, order_id) allows Index Only Scans. Chapter 6.';

-- ---------------------------------------------------------------------
-- 2. VACUUM ANALYZE
--    ANALYZE refreshes the statistics the planner uses to choose a plan.
--    VACUUM updates the visibility map: an Index Only Scan can skip the
--    table only for pages marked "all visible" (Heap Fetches: 0).
--    VACUUM cannot run inside a transaction, so there is no BEGIN here.
-- ---------------------------------------------------------------------
VACUUM (ANALYZE) core.order_products;

\timing off

-- ---------------------------------------------------------------------
-- 3. Check: all indexes of schema core with their size
-- ---------------------------------------------------------------------
SELECT i.indrelid::regclass                          AS table_name,
       i.indexrelid::regclass                        AS index_name,
       pg_get_indexdef(i.indexrelid)                 AS definition,
       pg_size_pretty(pg_relation_size(i.indexrelid)) AS size
FROM   pg_index i
WHERE  i.indrelid::regclass::text LIKE 'core.%'
ORDER  BY pg_relation_size(i.indexrelid) DESC;
