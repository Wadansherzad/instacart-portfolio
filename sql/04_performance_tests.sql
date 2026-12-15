/* =====================================================================
   04_performance_tests.sql  |  Instacart portfolio, Chapter 6: Performance
   ---------------------------------------------------------------------
   Six typical queries from the business questions, measured with
   EXPLAIN (ANALYZE, BUFFERS). Run this script twice:
     1. BEFORE sql/04_indexes.sql   (baseline)
     2. AFTER  sql/04_indexes.sql   (to see what the indexes changed)
   and copy the "Execution Time" lines into docs/PERFORMANCE_LOG.md.

   EXPLAIN ANALYZE really runs each query, so the script takes about
   1 minute. Each query is run twice; use the SECOND time: the first run
   may read data from disk, the second finds it in memory (cache).
   Times depend on the computer; the PLAN (which nodes) is what matters.

   Run from the project folder (PowerShell); -o writes the results to a file:
     psql -U postgres -h localhost -d instacart -f sql/04_performance_tests.sql -o reports/performance/before.txt
   (after the indexes: ... -o reports/performance/after.txt)
   It only reads data: nothing is changed.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

-- ---------------------------------------------------------------------
-- B1  Product page: weekday profile of ONE typical product
--     (Organic Garlic Hummus, product_id 7936, in 985 order rows)
-- ---------------------------------------------------------------------
\qecho '=== B1 weekday profile of product 7936 (run 1 of 2)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_dow, count(*) AS items
FROM   core.order_products op
JOIN   core.orders o ON o.order_id = op.order_id
WHERE  op.product_id = 7936
GROUP  BY o.order_dow
ORDER  BY o.order_dow;
\qecho '=== B1 (run 2 of 2: use this time)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_dow, count(*) AS items
FROM   core.order_products op
JOIN   core.orders o ON o.order_id = op.order_id
WHERE  op.product_id = 7936
GROUP  BY o.order_dow
ORDER  BY o.order_dow;

-- ---------------------------------------------------------------------
-- B2  The same for the MOST popular product
--     (Banana, product_id 24852, in 491,291 order rows)
-- ---------------------------------------------------------------------
\qecho '=== B2 weekday profile of product 24852 (run 1 of 2)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_dow, count(*) AS items
FROM   core.order_products op
JOIN   core.orders o ON o.order_id = op.order_id
WHERE  op.product_id = 24852
GROUP  BY o.order_dow
ORDER  BY o.order_dow;
\qecho '=== B2 (run 2 of 2: use this time)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_dow, count(*) AS items
FROM   core.order_products op
JOIN   core.orders o ON o.order_id = op.order_id
WHERE  op.product_id = 24852
GROUP  BY o.order_dow
ORDER  BY o.order_dow;

-- ---------------------------------------------------------------------
-- B3  Bought together: products most often in the same order as 7936
-- ---------------------------------------------------------------------
\qecho '=== B3 products bought together with 7936 (run 1 of 2)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT op2.product_id, count(*) AS times_together
FROM   core.order_products op1
JOIN   core.order_products op2 ON  op2.order_id   = op1.order_id
                               AND op2.product_id <> op1.product_id
WHERE  op1.product_id = 7936
GROUP  BY op2.product_id
ORDER  BY times_together DESC
LIMIT  5;
\qecho '=== B3 (run 2 of 2: use this time)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT op2.product_id, count(*) AS times_together
FROM   core.order_products op1
JOIN   core.order_products op2 ON  op2.order_id   = op1.order_id
                               AND op2.product_id <> op1.product_id
WHERE  op1.product_id = 7936
GROUP  BY op2.product_id
ORDER  BY times_together DESC
LIMIT  5;

-- ---------------------------------------------------------------------
-- B4  Customer page: all orders of ONE customer with their item counts
-- ---------------------------------------------------------------------
\qecho '=== B4 order history of customer 1 (run 1 of 2)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_number, count(op.product_id) AS items
FROM   core.orders o
LEFT   JOIN core.order_products op ON op.order_id = o.order_id
WHERE  o.user_id = 1
GROUP  BY o.order_number
ORDER  BY o.order_number;
\qecho '=== B4 (run 2 of 2: use this time)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT o.order_number, count(op.product_id) AS items
FROM   core.orders o
LEFT   JOIN core.order_products op ON op.order_id = o.order_id
WHERE  o.user_id = 1
GROUP  BY o.order_number
ORDER  BY o.order_number;

-- ---------------------------------------------------------------------
-- B5  Dashboard total: items per department (reads ALL 33.8M rows)
-- ---------------------------------------------------------------------
\qecho '=== B5 items per department (run 1 of 2)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT p.department_id, count(*) AS items
FROM   core.order_products op
JOIN   core.products p ON p.product_id = op.product_id
GROUP  BY p.department_id;
\qecho '=== B5 (run 2 of 2: use this time)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
SELECT p.department_id, count(*) AS items
FROM   core.order_products op
JOIN   core.products p ON p.product_id = op.product_id
GROUP  BY p.department_id;

-- ---------------------------------------------------------------------
-- B6  Heavy window function: check C09 from Chapter 5
--     (numbers every purchase per customer and product; sorts 33.8M rows)
-- ---------------------------------------------------------------------
\qecho '=== B6 check C09 (only once: it takes the longest)'
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF)
WITH purchases AS (
    SELECT op.reordered,
           ROW_NUMBER() OVER (PARTITION BY o.user_id, op.product_id
                              ORDER BY o.order_number) AS nth_purchase
    FROM   core.order_products op
    JOIN   core.orders o ON o.order_id = op.order_id)
SELECT count(*) FROM purchases
WHERE  (nth_purchase = 1 AND reordered = 1)
   OR  (nth_purchase > 1 AND reordered = 0);
