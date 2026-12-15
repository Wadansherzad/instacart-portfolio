/* =====================================================================
   06_powerbi_views.sql  |  Instacart portfolio, Chapter 9: Power BI
   ---------------------------------------------------------------------
   Builds the data that the Power BI report imports. Two schemas:

     reporting_base  STORED results: materialized views (computed once
                     from the 33.8 million item rows) and the Q5 pairs
                     table (loaded from reports/analysis/q5_product_pairs.csv).
                     Power BI does NOT read this schema.
     reporting       PLAIN VIEWS only: the 12 tables of the Power BI model.
                     Power BI reads this schema and nothing else.

   Why two layers?
     - Speed: the heavy aggregation runs once here (about 1-2 minutes),
       not every time Power BI refreshes or previews a table.
       Measured on the test server: about 50 seconds for the whole script.
     - Power BI's PostgreSQL navigator does not list materialized views,
       so each one is shown through a plain view on top of it.
     - The plain views are a stable "contract": names and columns the
       report depends on, documented with COMMENT.

   Requirements: Chapters 4-6 done (core tables loaded, index created) and
   Chapter 8 done (reports/analysis/q5_product_pairs.csv exists).
   Run from the project folder (the \copy path is relative to it):
     psql -U postgres -h localhost -d instacart -f sql/06_powerbi_views.sql

   Re-runnable: both schemas are dropped and built again.
   After reloading core data, run this script again (simplest), or run
   REFRESH MATERIALIZED VIEW for each reporting_base.mv_* in the order below
   (mv_order first: the others read from it).
   ===================================================================== */

\set ON_ERROR_STOP on
\timing on

BEGIN;

DROP SCHEMA IF EXISTS reporting      CASCADE;
DROP SCHEMA IF EXISTS reporting_base CASCADE;
CREATE SCHEMA reporting_base;
CREATE SCHEMA reporting;
COMMENT ON SCHEMA reporting_base IS
  'Stored results for the Power BI report (materialized views, Q5 pairs). Not read by Power BI.';
COMMENT ON SCHEMA reporting IS
  'Plain views read by the Power BI report (Import mode). One view = one Power BI table.';

-- =====================================================================
-- Part A: stored results (reporting_base)
-- =====================================================================

-- A1. One row per order (all 3,421,083) with its basket size and reorders.
--     items and reorders are NULL for the 75,000 test orders (no product rows).
--     Several results below start from this table (3.4 million rows)
--     instead of from order_products (33.8 million rows).
CREATE MATERIALIZED VIEW reporting_base.mv_order AS
SELECT o.order_id,
       o.user_id,
       o.order_number,
       o.order_dow,
       o.order_hour_of_day,
       o.days_since_prior_order,
       po.items,
       po.reorders
FROM   core.orders o
LEFT   JOIN (SELECT order_id, count(*) AS items, sum(reordered) AS reorders
             FROM   core.order_products
             GROUP  BY order_id) AS po ON po.order_id = o.order_id;

-- A2. One row per product that was ordered (49,685).
--     expected_first = sum of 1 / basket size: how often the product would
--     be first in the cart if the order in the cart were random (Chapter 7, Q3.5).
CREATE MATERIALIZED VIEW reporting_base.mv_product AS
SELECT op.product_id,
       count(*)                                            AS items,
       sum(op.reordered)                                   AS reorders,
       count(*) FILTER (WHERE op.add_to_cart_order = 1)    AS first_in_cart,
       sum(1.0::float8 / o.items)                          AS expected_first
FROM   core.order_products op
JOIN   reporting_base.mv_order o ON o.order_id = op.order_id
GROUP  BY op.product_id;

-- A3. Items per department, day and hour (21 x 7 x 24 = 3,528 rows at most).
CREATE MATERIALIZED VIEW reporting_base.mv_department_time AS
SELECT p.department_id,
       o.order_dow,
       o.order_hour_of_day,
       count(*)           AS items,
       sum(op.reordered)  AS reorders
FROM   core.order_products op
JOIN   core.orders   o ON o.order_id   = op.order_id
JOIN   core.products p ON p.product_id = op.product_id
GROUP  BY p.department_id, o.order_dow, o.order_hour_of_day;

-- A4. Items per department and position in the cart (11 = 11th or later).
CREATE MATERIALIZED VIEW reporting_base.mv_cart_position AS
SELECT p.department_id,
       least(op.add_to_cart_order, 11)  AS cart_position,
       count(*)                         AS items,
       sum(op.reordered)                AS reorders
FROM   core.order_products op
JOIN   core.products p ON p.product_id = op.product_id
GROUP  BY p.department_id, least(op.add_to_cart_order, 11);

-- A5. One row per customer (206,209) with the Chapter 7 features and segment.
--     Same definitions as sql/05_analysis/04 and 06:
--       avg_gap_days  over all orders (the first order has no gap)
--       avg_basket    over orders with product rows
--       reorder_rate  FIRST ORDER EXCLUDED (it cannot contain reorders)
--       span_days     relative timeline: days from first to last order
--                     (a minimum: gaps of "30 or more" count as 30)
CREATE MATERIALIZED VIEW reporting_base.mv_customer AS
WITH c AS (
    SELECT user_id,
           count(*)                                       AS orders,
           avg(days_since_prior_order)                    AS avg_gap_days,
           avg(items)                                     AS avg_basket,
           sum(reorders) FILTER (WHERE order_number > 1)::float8
             / sum(items) FILTER (WHERE order_number > 1) AS reorder_rate,
           sum(coalesce(days_since_prior_order, 0))       AS span_days
    FROM   reporting_base.mv_order
    GROUP  BY user_id
)
SELECT user_id,
       orders,
       avg_gap_days::float8                               AS avg_gap_days,
       avg_basket::float8                                 AS avg_basket,
       reorder_rate,
       span_days,
       CASE WHEN avg_gap_days <= 15 THEN 'Frequent' ELSE 'Occasional' END AS frequency_group,
       CASE WHEN reorder_rate >= 0.5 THEN 'routine' ELSE 'explorer' END   AS habit_group
FROM   c;

-- A6. Lifecycle: orders with product rows per order number and per
--     customer group (by the customer's total number of orders).
--     The group makes the survivorship trap visible (Chapter 7, Q6):
--     "all customers" vs "the same customers who reach order 50".
CREATE MATERIALIZED VIEW reporting_base.mv_lifecycle AS
SELECT o.order_number,
       CASE WHEN c.orders < 10 THEN '04-09 orders'
            WHEN c.orders < 20 THEN '10-19 orders'
            WHEN c.orders < 50 THEN '20-49 orders'
            ELSE '50-100 orders' END                 AS customer_group,
       count(*)                                      AS orders,
       sum(o.items)                                  AS items,
       sum(o.reorders)                               AS reorders,
       sum(o.days_since_prior_order)                 AS gap_days_sum,
       count(o.days_since_prior_order)               AS gap_days_count
FROM   reporting_base.mv_order o
JOIN   reporting_base.mv_customer c ON c.user_id = o.user_id
WHERE  o.items IS NOT NULL
GROUP  BY o.order_number, customer_group;

-- A7. Q5 product pairs from Chapter 8 (12,394 rows), loaded from the CSV
--     that python/market_basket.py wrote. A table, not a view: the numbers
--     were computed in Python, not in SQL.
CREATE TABLE reporting_base.product_pairs (
    product_a          INTEGER  NOT NULL REFERENCES core.products (product_id),
    product_b          INTEGER  NOT NULL REFERENCES core.products (product_id),
    orders_a           INTEGER  NOT NULL,
    orders_b           INTEGER  NOT NULL,
    orders_ab          INTEGER  NOT NULL,
    support            FLOAT8   NOT NULL,
    confidence_a_to_b  FLOAT8   NOT NULL,
    confidence_b_to_a  FLOAT8   NOT NULL,
    lift               FLOAT8   NOT NULL,
    name_a             TEXT     NOT NULL,
    department_a       TEXT     NOT NULL,
    name_b             TEXT     NOT NULL,
    department_b       TEXT     NOT NULL,
    PRIMARY KEY (product_a, product_b)
);
\copy reporting_base.product_pairs FROM 'reports/analysis/q5_product_pairs.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

-- =====================================================================
-- Part B: the views Power BI imports (reporting)
-- dim_  = tables you filter and group by (one row per thing)
-- fact_ = tables with the numbers (counts), linked to the dim_ tables
-- =====================================================================

CREATE VIEW reporting.dim_department AS
SELECT department_id,
       department,
       department IN ('missing', 'other') AS is_placeholder
FROM   core.departments;
COMMENT ON VIEW reporting.dim_department IS
  '21 departments. is_placeholder = true for "missing" and "other".';

CREATE VIEW reporting.dim_product AS
SELECT p.product_id,
       p.product_name,
       a.aisle,
       p.department_id,
       coalesce(mp.items, 0)           AS items,
       coalesce(mp.reorders, 0)        AS reorders,
       coalesce(mp.first_in_cart, 0)   AS first_in_cart,
       coalesce(mp.expected_first, 0)  AS expected_first
FROM   core.products p
JOIN   core.aisles a ON a.aisle_id = p.aisle_id
LEFT   JOIN reporting_base.mv_product mp ON mp.product_id = p.product_id;
COMMENT ON VIEW reporting.dim_product IS
  '49,688 products with aisle and their counts (one row per product, so the counts live here). '
  '3 products were never ordered: items = 0. items = number of orders that contain the product.';

CREATE VIEW reporting.dim_day AS
SELECT d                    AS order_dow,
       'Day ' || d          AS day_label
FROM   generate_series(0, 6) AS d;
COMMENT ON VIEW reporting.dim_day IS
  'Days 0-6. The mapping to weekday names is NOT documented, so no names are given.';

CREATE VIEW reporting.dim_hour AS
SELECT h                                    AS order_hour_of_day,
       lpad(h::text, 2, '0') || ':00'       AS hour_label,
       CASE WHEN h <  6 THEN '1 Night (00-05)'
            WHEN h < 12 THEN '2 Morning (06-11)'
            WHEN h < 18 THEN '3 Afternoon (12-17)'
            ELSE             '4 Evening (18-23)' END AS day_part
FROM   generate_series(0, 23) AS h;
COMMENT ON VIEW reporting.dim_hour IS 'Hours 0-23 with a label and a part of the day.';

CREATE VIEW reporting.fact_order_time AS
SELECT order_dow, order_hour_of_day, count(*) AS orders
FROM   reporting_base.mv_order
GROUP  BY order_dow, order_hour_of_day;
COMMENT ON VIEW reporting.fact_order_time IS
  'Orders per day and hour (168 rows). All 3,421,083 orders, test orders included.';

CREATE VIEW reporting.fact_department_time AS
SELECT department_id, order_dow, order_hour_of_day, items, reorders
FROM   reporting_base.mv_department_time;
COMMENT ON VIEW reporting.fact_department_time IS 'Items per department, day and hour.';

CREATE VIEW reporting.fact_cart_position AS
SELECT department_id, cart_position, items, reorders
FROM   reporting_base.mv_cart_position;
COMMENT ON VIEW reporting.fact_cart_position IS
  'Items per department and position in the cart. 11 = 11th or later.';

CREATE VIEW reporting.fact_basket_size AS
SELECT items AS basket_size, count(*) AS orders
FROM   reporting_base.mv_order
WHERE  items IS NOT NULL
GROUP  BY items;
COMMENT ON VIEW reporting.fact_basket_size IS
  'Orders per basket size (number of different products). 3,346,083 orders with product rows.';

CREATE VIEW reporting.dim_customer AS
SELECT user_id,
       orders,
       round(avg_gap_days::numeric, 2)   AS avg_gap_days,
       round(avg_basket::numeric, 2)     AS avg_basket,
       round(reorder_rate::numeric, 4)   AS reorder_rate,
       span_days,
       frequency_group,
       habit_group,
       frequency_group || ' ' || habit_group AS segment
FROM   reporting_base.mv_customer;
COMMENT ON VIEW reporting.dim_customer IS
  '206,209 customers (all have 4-100 orders). Segment rules at the medians: frequent = average gap '
  '<= 15 days, routine = reorder rate (first order excluded) >= 0.50. span_days is a minimum.';

CREATE VIEW reporting.fact_lifecycle AS
SELECT order_number, customer_group, orders, items, reorders, gap_days_sum, gap_days_count
FROM   reporting_base.mv_lifecycle;
COMMENT ON VIEW reporting.fact_lifecycle IS
  'Orders with product rows per order number and customer group. Average gap = '
  'gap_days_sum / gap_days_count (order 1 has no gap).';

CREATE VIEW reporting.fact_product_rules AS
SELECT product_a AS product_id, product_b AS then_product_id,
       name_b AS then_product_name, department_b AS then_department,
       orders_ab AS orders_together, support,
       confidence_a_to_b AS confidence, lift, true AS is_main_direction
FROM   reporting_base.product_pairs
UNION ALL
SELECT product_b, product_a, name_a, department_a,
       orders_ab, support, confidence_b_to_a, lift, false
FROM   reporting_base.product_pairs;
COMMENT ON VIEW reporting.fact_product_rules IS
  'Q5 rules "if product_id is bought, then then_product_id": each of the 12,394 pairs in both '
  'directions (24,788 rows). Filter is_main_direction = true to list each pair once.';

CREATE VIEW reporting.quality_summary AS
SELECT check_id, category, description, severity, actual, expected,
       CASE WHEN expected IS NULL     THEN 'INFO'
            WHEN actual = expected    THEN 'PASS'
            WHEN severity = 'warning' THEN 'WARN'
            ELSE 'FAIL' END AS status,
       run_at
FROM   quality.check_results
WHERE  run_at = (SELECT max(run_at) FROM quality.check_results);
COMMENT ON VIEW reporting.quality_summary IS
  'Latest run of the Chapter 5 quality checks (18 rows) with PASS / WARN / FAIL / INFO.';

COMMIT;

-- Planner statistics for the new stored results
ANALYZE reporting_base.mv_order, reporting_base.mv_product, reporting_base.mv_department_time,
        reporting_base.mv_cart_position, reporting_base.mv_customer, reporting_base.mv_lifecycle,
        reporting_base.product_pairs;

-- ---------------------------------------------------------------------
-- Check: rows per Power BI view
-- ---------------------------------------------------------------------
SELECT 'dim_department'       AS view_name, count(*) AS rows FROM reporting.dim_department
UNION ALL SELECT 'dim_product',          count(*) FROM reporting.dim_product
UNION ALL SELECT 'dim_day',              count(*) FROM reporting.dim_day
UNION ALL SELECT 'dim_hour',             count(*) FROM reporting.dim_hour
UNION ALL SELECT 'dim_customer',         count(*) FROM reporting.dim_customer
UNION ALL SELECT 'fact_order_time',      count(*) FROM reporting.fact_order_time
UNION ALL SELECT 'fact_department_time', count(*) FROM reporting.fact_department_time
UNION ALL SELECT 'fact_cart_position',   count(*) FROM reporting.fact_cart_position
UNION ALL SELECT 'fact_basket_size',     count(*) FROM reporting.fact_basket_size
UNION ALL SELECT 'fact_lifecycle',       count(*) FROM reporting.fact_lifecycle
UNION ALL SELECT 'fact_product_rules',   count(*) FROM reporting.fact_product_rules
UNION ALL SELECT 'quality_summary',      count(*) FROM reporting.quality_summary
ORDER  BY view_name;
