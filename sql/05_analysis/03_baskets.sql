/* =====================================================================
   05_analysis/03_baskets.sql  |  Chapter 7, business question 3
   How large are baskets, and what is added to the cart first?
   ---------------------------------------------------------------------
   Basket size = number of DIFFERENT products in one order (rows in
   core.order_products). Quantities are not in the data.
   Only the 3,346,083 prior + train orders have product rows.
   Read-only. Takes about 25 seconds.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

\qecho '=== Q3.1 Basket size: average, median, 90th percentile, smallest, largest'
WITH basket AS (
    SELECT order_id, count(*) AS basket_size
    FROM   core.order_products
    GROUP  BY order_id
)
SELECT count(*)                                                    AS orders,
       round(avg(basket_size), 2)                                  AS avg_size,
       percentile_cont(0.5) WITHIN GROUP (ORDER BY basket_size)    AS median_size,
       percentile_cont(0.9) WITHIN GROUP (ORDER BY basket_size)    AS p90_size,
       min(basket_size)                                            AS min_size,
       max(basket_size)                                            AS max_size
FROM   basket;

\qecho '=== Q3.2 Basket size bands'
WITH basket AS (
    SELECT order_id, count(*) AS basket_size
    FROM   core.order_products
    GROUP  BY order_id
)
SELECT CASE WHEN basket_size <=  5 THEN '01-05'
            WHEN basket_size <= 10 THEN '06-10'
            WHEN basket_size <= 15 THEN '11-15'
            WHEN basket_size <= 20 THEN '16-20'
            WHEN basket_size <= 30 THEN '21-30'
            ELSE '31+' END                                  AS size_band,
       count(*)                                             AS orders,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)   AS pct_of_orders
FROM   basket
GROUP  BY size_band
ORDER  BY size_band;

\qecho '=== Q3.3 Reorder rate by position in the cart (11 = 11th or later)'
SELECT least(add_to_cart_order, 11)   AS cart_position,
       count(*)                       AS items,
       round(avg(reordered), 3)       AS reorder_rate
FROM   core.order_products
GROUP  BY cart_position
ORDER  BY cart_position;

\qecho '=== Q3.4 Products most often added to the cart first'
WITH per_product AS (
    SELECT product_id,
           count(*) FILTER (WHERE add_to_cart_order = 1)   AS first_in_cart,
           count(*)                                        AS items
    FROM   core.order_products
    GROUP  BY product_id
    ORDER  BY first_in_cart DESC
    LIMIT  10
)
SELECT p.product_name,
       pp.first_in_cart,
       pp.items,
       round(1.0 * pp.first_in_cart / pp.items, 3)   AS first_rate
FROM   per_product pp
JOIN   core.products p ON p.product_id = pp.product_id
ORDER  BY pp.first_in_cart DESC;

\qecho '=== Q3.5 Which departments go into the cart first? Raw and basket-size adjusted'
WITH basket AS (
    SELECT order_id, count(*) AS basket_size
    FROM   core.order_products
    GROUP  BY order_id
),
dept AS (
    SELECT p.department_id,
           count(*)                                       AS items,
           count(*) FILTER (WHERE op.add_to_cart_order = 1) AS first_items,
           sum(1.0 / b.basket_size)                       AS expected_first
    FROM   core.order_products op
    JOIN   basket        b ON b.order_id   = op.order_id
    JOIN   core.products p ON p.product_id = op.product_id
    GROUP  BY p.department_id
)
SELECT d.department,
       round(100.0 * first_items / sum(first_items) OVER (), 1)  AS pct_of_first_items,
       round(100.0 * items / sum(items) OVER (), 1)              AS pct_of_all_items,
       round((1.0 * first_items / sum(first_items) OVER ())
             / (1.0 * items / sum(items) OVER ()), 2)            AS raw_index,
       round(first_items / expected_first, 2)                    AS adjusted_index
FROM   dept
JOIN   core.departments d ON d.department_id = dept.department_id
ORDER  BY adjusted_index DESC;
-- raw_index: share of first items / share of all items (1.00 = average).
-- adjusted_index: first items / items EXPECTED first if the order in the
-- cart were random. In a basket of n items each item is first with chance
-- 1/n, so expected_first = sum of 1/n. This removes the basket-size effect:
-- items from small baskets are first more often just by chance.
