/* =====================================================================
   05_analysis/06_customer_lifecycle.sql  |  Chapter 7, question 6
   How does behaviour change over a customer's lifecycle
   (1st order vs 10th vs 50th)?
   ---------------------------------------------------------------------
   The lifecycle is measured by order_number (1 = first order).
   TRAP (survivorship bias): only very active customers ever reach order
   50, so comparing "all 1st orders" with "all 50th orders" compares
   DIFFERENT people. Q6.1 shows that naive view; Q6.2 repeats it for the
   SAME customers (everyone with 50+ orders) to separate the two effects.
   Q6.3 builds a relative timeline per customer (day 0 = first order) by
   adding up days_since_prior_order. No calendar dates are invented.
   Read-only. Takes about 25 seconds.
   ===================================================================== */

\set ON_ERROR_STOP on
\pset pager off

\qecho '=== Q6.1 Naive view: all orders grouped by order number'
WITH per_order AS (
    SELECT order_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY order_id
)
SELECT CASE WHEN o.order_number <=  3 THEN lpad(o.order_number::text, 2, '0')
            WHEN o.order_number <=  5 THEN '04-05'
            WHEN o.order_number <= 10 THEN '06-10'
            WHEN o.order_number <= 20 THEN '11-20'
            WHEN o.order_number <= 50 THEN '21-50'
            ELSE '51-100' END                            AS order_stage,
       count(*)                                          AS orders,
       count(DISTINCT o.user_id)                         AS customers,
       round(avg(po.items), 2)                           AS avg_basket,
       round(1.0 * sum(po.reorders) / sum(po.items), 3)  AS reorder_rate,
       round(avg(o.days_since_prior_order), 1)           AS avg_gap_days
FROM   core.orders o
JOIN   per_order po ON po.order_id = o.order_id
GROUP  BY order_stage
ORDER  BY order_stage;

\qecho '=== Q6.2 Same customers: everyone with 50 or more orders'
WITH per_order AS (
    SELECT order_id, count(*) AS items, sum(reordered) AS reorders
    FROM   core.order_products
    GROUP  BY order_id
),
cohort AS (
    SELECT user_id
    FROM   core.orders
    GROUP  BY user_id
    HAVING max(order_number) >= 50
)
SELECT o.order_number,
       count(*)                                          AS orders,
       round(avg(po.items), 2)                           AS avg_basket,
       round(1.0 * sum(po.reorders) / sum(po.items), 3)  AS reorder_rate,
       round(avg(o.days_since_prior_order), 1)           AS avg_gap_days
FROM   core.orders o
JOIN   cohort    c  ON c.user_id   = o.user_id
JOIN   per_order po ON po.order_id = o.order_id
WHERE  o.order_number IN (1, 2, 3, 5, 10, 20, 30, 40, 50)
GROUP  BY o.order_number
ORDER  BY o.order_number;
-- The cohort has 11,464 customers. Order 50 shows fewer orders because for
-- some customers it is their test order, which has no product rows.

\qecho '=== Q6.3 Relative timeline: days from first to last order per customer'
WITH timeline AS (
    SELECT user_id,
           sum(coalesce(days_since_prior_order, 0))
               OVER (PARTITION BY user_id ORDER BY order_number) AS customer_day
    FROM   core.orders
),
span AS (
    SELECT user_id, max(customer_day) AS span_days
    FROM   timeline
    GROUP  BY user_id
)
SELECT count(*)                                                    AS customers,
       percentile_cont(0.25) WITHIN GROUP (ORDER BY span_days)    AS p25_days,
       percentile_cont(0.5)  WITHIN GROUP (ORDER BY span_days)    AS median_days,
       percentile_cont(0.75) WITHIN GROUP (ORDER BY span_days)    AS p75_days,
       max(span_days)                                             AS max_days,
       count(*) FILTER (WHERE span_days >= 355)                   AS customers_355_plus
FROM   span;
-- customer_day is a running total (window SUM): day of each order counted
-- from the customer's first order. Gaps of "30 or more" count as 30, so
-- every span is a MINIMUM. No span is above 365 and many end just below
-- it: the sample seems to cover at most about one year per customer
-- (an observation, not documented by Instacart).
