/* =====================================================================
   05_analysis/04_customer_segments.sql  |  Chapter 7, question 4
   Which customer segments exist by order frequency and reorder behaviour?
   ---------------------------------------------------------------------
   Step 1 builds ONE ROW PER CUSTOMER (206,209) with four features:
     orders        number of orders (4 to 100 in this Kaggle sample)
     avg_gap_days  average days between orders (first order has none;
                   values are capped at 30, so long gaps are understated)
     avg_basket    average items per order (orders with product rows)
     reorder_rate  share of reordered items, FIRST ORDER EXCLUDED: a first
                   order cannot contain reorders and would push down the
                   rate of customers with few orders.
   Step 2 splits customers on two rules, both at the median (Q4.1):
     frequent   = avg_gap_days <= 15      occasional = more than 15
     routine    = reorder_rate >= 0.50    explorer   = less than 0.50
   No dates exist, so there is no "recency" (days since last order).
   All customers have 4+ orders: segments describe repeat customers only.
   Read-only. Takes about 25 seconds.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

\qecho '=== Q4.1 Distribution of the customer features (percentiles)'
WITH per_order AS (
    SELECT order_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY order_id
),
customer AS (
    SELECT o.user_id,
           count(*)                                 AS orders,
           avg(o.days_since_prior_order)            AS avg_gap_days,
           avg(po.items)                            AS avg_basket,
           sum(po.reorders) FILTER (WHERE o.order_number > 1)::numeric
             / sum(po.items) FILTER (WHERE o.order_number > 1) AS reorder_rate
    FROM   core.orders o
    LEFT   JOIN per_order po ON po.order_id = o.order_id
    GROUP  BY o.user_id
)
SELECT feature, round(p[1], 2) AS p10, round(p[2], 2) AS p25, round(p[3], 2) AS median,
       round(p[4], 2) AS p75, round(p[5], 2) AS p90
FROM (
    SELECT 'orders' AS feature, 1 AS sort,
           percentile_cont(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9])
             WITHIN GROUP (ORDER BY orders)::numeric[] AS p FROM customer
    UNION ALL
    SELECT 'avg_gap_days', 2, percentile_cont(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9])
             WITHIN GROUP (ORDER BY avg_gap_days)::numeric[] FROM customer
    UNION ALL
    SELECT 'avg_basket', 3, percentile_cont(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9])
             WITHIN GROUP (ORDER BY avg_basket)::numeric[] FROM customer
    UNION ALL
    SELECT 'reorder_rate', 4, percentile_cont(ARRAY[0.1, 0.25, 0.5, 0.75, 0.9])
             WITHIN GROUP (ORDER BY reorder_rate)::numeric[] FROM customer
) AS dist
ORDER BY sort;

\qecho '=== Q4.2 Segment profiles (frequent/occasional x routine/explorer)'
WITH per_order AS (
    SELECT order_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY order_id
),
customer AS (
    SELECT o.user_id,
           count(*)                                 AS orders,
           avg(o.days_since_prior_order)            AS avg_gap_days,
           avg(po.items)                            AS avg_basket,
           sum(po.reorders) FILTER (WHERE o.order_number > 1)::numeric
             / sum(po.items) FILTER (WHERE o.order_number > 1) AS reorder_rate
    FROM   core.orders o
    LEFT   JOIN per_order po ON po.order_id = o.order_id
    GROUP  BY o.user_id
),
segmented AS (
    SELECT *,
           CASE WHEN avg_gap_days <= 15 THEN 'Frequent' ELSE 'Occasional' END
           || ' ' ||
           CASE WHEN reorder_rate >= 0.5 THEN 'routine' ELSE 'explorer' END AS segment
    FROM   customer
)
SELECT segment,
       count(*)                                                  AS customers,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1)        AS pct_customers,
       round(100.0 * sum(orders) / sum(sum(orders)) OVER (), 1)  AS pct_orders,
       round(avg(orders), 1)                                     AS avg_orders,
       round(avg(avg_gap_days), 1)                               AS avg_gap_days,
       round(avg(avg_basket), 1)                                 AS avg_basket,
       round(avg(reorder_rate), 3)                               AS avg_reorder_rate
FROM   segmented
GROUP  BY segment
ORDER  BY segment;
