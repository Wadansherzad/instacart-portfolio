/* =====================================================================
   05_analysis/01_shopping_times.sql  |  Chapter 7, business question 1
   When do customers shop (day x hour), and does it differ by department?
   ---------------------------------------------------------------------
   Grain: Q1.1-Q1.3 count ORDERS (all 3,421,083, test orders included:
   their day and hour are known). Q1.4 counts ITEMS (order_products),
   because departments are a property of products.
   order_dow 0-6: the mapping to weekday names is NOT documented, so the
   results keep the numbers 0-6 and give no weekday names.
   Read-only: nothing is changed. Takes about 15 seconds.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

\qecho '=== Q1.1 Orders per day of week (0-6, names not documented)'
SELECT order_dow,
       count(*)                                           AS orders,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_orders
FROM   core.orders
GROUP  BY order_dow
ORDER  BY order_dow;

\qecho '=== Q1.2 Heatmap: orders per hour (rows) and day of week (columns)'
SELECT order_hour_of_day                         AS hour,
       count(*) FILTER (WHERE order_dow = 0)     AS dow_0,
       count(*) FILTER (WHERE order_dow = 1)     AS dow_1,
       count(*) FILTER (WHERE order_dow = 2)     AS dow_2,
       count(*) FILTER (WHERE order_dow = 3)     AS dow_3,
       count(*) FILTER (WHERE order_dow = 4)     AS dow_4,
       count(*) FILTER (WHERE order_dow = 5)     AS dow_5,
       count(*) FILTER (WHERE order_dow = 6)     AS dow_6,
       count(*)                                  AS all_days,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS pct_of_orders
FROM   core.orders
GROUP  BY order_hour_of_day
ORDER  BY hour;

\qecho '=== Q1.3 The 10 busiest day-hour slots (out of 7 x 24 = 168)'
SELECT order_dow,
       order_hour_of_day                                   AS hour,
       count(*)                                            AS orders,
       round(100.0 * count(*) / sum(count(*)) OVER (), 2)  AS pct_of_orders,
       rank() OVER (ORDER BY count(*) DESC)                AS slot_rank
FROM   core.orders
GROUP  BY order_dow, order_hour_of_day
ORDER  BY slot_rank
LIMIT  10;

\qecho '=== Q1.4 Timing profile per department (items), compared with all items'
WITH dept AS (
    SELECT p.department_id,
           count(*)                                             AS items,
           avg(o.order_hour_of_day)                             AS avg_hour,
           count(*) FILTER (WHERE o.order_dow IN (0, 1))        AS items_dow_01,
           count(*) FILTER (WHERE o.order_hour_of_day >= 18)    AS items_evening
    FROM   core.order_products op
    JOIN   core.orders   o ON o.order_id   = op.order_id
    JOIN   core.products p ON p.product_id = op.product_id
    GROUP  BY p.department_id
)
SELECT d.department,
       items,
       round(avg_hour, 2)                                        AS avg_hour,
       round(100.0 * items_dow_01 / items, 1)                    AS pct_dow_01,
       round(100.0 * items_dow_01 / items
           - 100.0 * sum(items_dow_01) OVER () / sum(items) OVER (), 1) AS dow_01_vs_all,
       round(100.0 * items_evening / items, 1)                   AS pct_evening,
       round(100.0 * items_evening / items
           - 100.0 * sum(items_evening) OVER () / sum(items) OVER (), 1) AS evening_vs_all
FROM   dept
JOIN   core.departments d ON d.department_id = dept.department_id
ORDER  BY dow_01_vs_all;
-- dow_01 = days 0 and 1 together (the two busiest days in Q1.1).
-- evening = hour 18 to 23. "vs_all" = difference in percentage points
-- from all items together: negative = less than average.
