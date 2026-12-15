/* =====================================================================
   05_analysis/02_departments_products.sql  |  Chapter 7, question 2
   Which departments, aisles and products drive volume,
   and which are reordered most?
   ---------------------------------------------------------------------
   Grain: one row of core.order_products = one product in one order
   ("item"). Volume = number of items (no quantities or prices exist).
   Reorder rate = share of items with reordered = 1. A customer's FIRST
   order cannot contain reorders, so rates describe repeat buying.
   Test orders have no product rows, so they drop out automatically.
   Pattern used several times: AGGREGATE FIRST (one pass over the table
   gives 49,685 rows per product), THEN JOIN the small lookup tables.
   Read-only. Takes about 25 seconds.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

\qecho '=== Q2.1 Overall: items, orders with products, products ordered, reorder rate'
WITH per_product AS (
    SELECT product_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY product_id
)
SELECT sum(items)                              AS items,
       (SELECT count(*) FROM (SELECT order_id FROM core.order_products
                              GROUP BY order_id) AS o) AS orders,
       count(*)                                AS products_ordered,
       round(sum(reorders) / sum(items), 3)    AS reorder_rate
FROM   per_product;
-- Products are counted from the per-product totals instead of with
-- count(DISTINCT product_id). Tested on the full data: one query with two
-- count(DISTINCT ...) took 12.7 s, this version 5.0 s.

\qecho '=== Q2.2 Departments: volume, share, reorder rate, products ordered'
WITH per_product AS (
    SELECT product_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY product_id
)
SELECT d.department,
       sum(pp.items)                                                AS items,
       round(100.0 * sum(pp.items) / sum(sum(pp.items)) OVER (), 1) AS pct_of_items,
       round(sum(pp.reorders) / sum(pp.items), 3)                   AS reorder_rate,
       count(*)                                                     AS products_ordered,
       rank() OVER (ORDER BY sum(pp.reorders) / sum(pp.items) DESC) AS reorder_rank
FROM   per_product pp
JOIN   core.products    p ON p.product_id    = pp.product_id
JOIN   core.departments d ON d.department_id = p.department_id
GROUP  BY d.department
ORDER  BY items DESC;

\qecho '=== Q2.3 Top 10 aisles by volume (of 134)'
WITH per_product AS (
    SELECT product_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY product_id
)
SELECT a.aisle,
       d.department,
       sum(pp.items)                                                AS items,
       round(100.0 * sum(pp.items) / sum(sum(pp.items)) OVER (), 1) AS pct_of_items,
       round(sum(pp.reorders) / sum(pp.items), 3)                   AS reorder_rate
FROM   per_product pp
JOIN   core.products    p ON p.product_id    = pp.product_id
JOIN   core.aisles      a ON a.aisle_id      = p.aisle_id
JOIN   core.departments d ON d.department_id = p.department_id
GROUP  BY a.aisle, d.department
ORDER  BY items DESC
LIMIT  10;

\qecho '=== Q2.4 Top 10 products by volume'
WITH per_product AS (
    SELECT product_id, count(*) AS items, avg(reordered) AS reorder_rate
    FROM   core.order_products
    GROUP  BY product_id
    ORDER  BY items DESC
    LIMIT  10
)
SELECT p.product_name, a.aisle, pp.items, round(pp.reorder_rate, 3) AS reorder_rate
FROM   per_product pp
JOIN   core.products p ON p.product_id = pp.product_id
JOIN   core.aisles   a ON a.aisle_id   = p.aisle_id
ORDER  BY pp.items DESC;

\qecho '=== Q2.5 Top 10 products by reorder rate (only products with at least 1,000 items)'
WITH per_product AS (
    SELECT product_id, count(*) AS items, avg(reordered) AS reorder_rate
    FROM   core.order_products
    GROUP  BY product_id
    HAVING count(*) >= 1000
)
SELECT p.product_name, a.aisle, pp.items, round(pp.reorder_rate, 3) AS reorder_rate
FROM   per_product pp
JOIN   core.products p ON p.product_id = pp.product_id
JOIN   core.aisles   a ON a.aisle_id   = p.aisle_id
ORDER  BY pp.reorder_rate DESC, pp.items DESC
LIMIT  10;
-- Why the 1,000 minimum: a product bought twice, once as a reorder, has a
-- rate of 0.5 from just two rows. Small counts give unstable rates.

\qecho '=== Q2.6 Concentration (Pareto): how many products make 50% / 80% of all items?'
WITH per_product AS (
    SELECT product_id, count(*) AS items
    FROM   core.order_products
    GROUP  BY product_id
),
ranked AS (
    SELECT items,
           row_number() OVER (ORDER BY items DESC, product_id)     AS product_rank,
           sum(items)   OVER (ORDER BY items DESC, product_id)     AS cumulative_items,
           sum(items)   OVER ()                                    AS total_items,
           count(*)     OVER ()                                    AS total_products
    FROM   per_product
)
SELECT min(product_rank) FILTER (WHERE cumulative_items >= 0.5 * total_items)
                                                         AS products_for_50pct,
       min(product_rank) FILTER (WHERE cumulative_items >= 0.8 * total_items)
                                                         AS products_for_80pct,
       max(total_products)                               AS products_ordered,
       round(100.0 * min(product_rank) FILTER (WHERE cumulative_items >= 0.8 * total_items)
             / max(total_products), 1)                   AS pct_products_for_80pct
FROM   ranked;
