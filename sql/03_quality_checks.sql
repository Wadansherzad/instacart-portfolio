/* =====================================================================
   03_quality_checks.sql  |  Instacart portfolio, Chapter 5: Data quality
   ---------------------------------------------------------------------
   Runs 18 data quality checks on the core tables and stores each result
   in quality.check_results, so every run is kept and can be compared.

   The constraints from 01_schema.sql already guarantee keys, links and
   value ranges. These checks test the rules constraints cannot express:
   rules across many rows or many tables, and facts we want to profile.

   Status of each check:
     PASS  actual = expected
     FAIL  actual <> expected, severity 'error'   -> must be investigated
     WARN  actual <> expected, severity 'warning' -> known issue, documented
     INFO  profile value, no expected value

   Run from the project folder (takes about 1 minute):
     psql -U postgres -h localhost -d instacart -f sql/03_quality_checks.sql
   Findings are explained in docs/DATA_QUALITY_FINDINGS.md.
   ===================================================================== */

\set ON_ERROR_STOP on

CREATE SCHEMA IF NOT EXISTS quality;

CREATE TABLE IF NOT EXISTS quality.check_results (
    run_at       TIMESTAMPTZ  NOT NULL,
    check_id     TEXT         NOT NULL,
    category     TEXT         NOT NULL,
    description  TEXT         NOT NULL,
    severity     TEXT         NOT NULL CHECK (severity IN ('error', 'warning', 'info')),
    actual       BIGINT       NOT NULL,
    expected     BIGINT,
    PRIMARY KEY (run_at, check_id)
);

-- One transaction: now() returns the same time for every row of this run.
BEGIN;

INSERT INTO quality.check_results
       (run_at, check_id, category, description, severity, actual, expected)

-- ---------------------------------------------------------------------
-- Completeness: is everything there that should be?
-- ---------------------------------------------------------------------
SELECT now(), 'C01', 'Completeness',
       'Tables whose row count differs from the source CSV count', 'error',
       (SELECT count(*)
        FROM (VALUES ('departments', (SELECT count(*) FROM core.departments), 21),
                     ('aisles',      (SELECT count(*) FROM core.aisles),      134),
                     ('products',    (SELECT count(*) FROM core.products),    49688),
                     ('customers',   (SELECT count(*) FROM core.customers),   206209),
                     ('orders',      (SELECT count(*) FROM core.orders),      3421083),
                     ('order_products', (SELECT count(*) FROM core.order_products), 33819106)
             ) AS t(table_name, actual, expected)
        WHERE actual <> expected), 0

UNION ALL
SELECT now(), 'C02', 'Completeness',
       'Prior/train orders without any product rows', 'error',
       (SELECT count(*) FROM core.orders o
        WHERE  o.eval_set IN ('prior', 'train')
        AND    NOT EXISTS (SELECT 1 FROM core.order_products op
                           WHERE op.order_id = o.order_id)), 0

UNION ALL
SELECT now(), 'C03', 'Completeness',
       'Test orders that have product rows (should have none)', 'error',
       (SELECT count(*) FROM core.orders o
        WHERE  o.eval_set = 'test'
        AND    EXISTS (SELECT 1 FROM core.order_products op
                       WHERE op.order_id = o.order_id)), 0

UNION ALL
SELECT now(), 'C04', 'Completeness',
       'Orders with empty days_since_prior_order (= first orders, one per customer)', 'error',
       (SELECT count(*) FROM core.orders WHERE days_since_prior_order IS NULL),
       (SELECT count(*) FROM core.customers)

-- ---------------------------------------------------------------------
-- Consistency: do related values agree with each other?
-- ---------------------------------------------------------------------
UNION ALL
SELECT now(), 'C05', 'Consistency',
       'order_products.source differs from orders.eval_set', 'error',
       (SELECT count(*) FROM core.order_products op
        JOIN   core.orders o ON o.order_id = op.order_id
        WHERE  op.source <> o.eval_set), 0

UNION ALL
SELECT now(), 'C06', 'Consistency',
       'Orders whose add_to_cart_order is not 1, 2, 3 ... without gaps or repeats', 'error',
       (SELECT count(*)
        FROM  (SELECT order_id
               FROM   core.order_products
               GROUP  BY order_id
               HAVING min(add_to_cart_order) <> 1
                  OR  max(add_to_cart_order) <> count(*)
                  OR  count(DISTINCT add_to_cart_order) <> count(*)) AS t), 0

UNION ALL
SELECT now(), 'C07', 'Consistency',
       'Customers whose order_number is not 1, 2, 3 ... without gaps', 'error',
       (SELECT count(*)
        FROM  (SELECT user_id
               FROM   core.orders
               GROUP  BY user_id
               HAVING min(order_number) <> 1
                  OR  max(order_number) <> count(*)) AS t), 0

UNION ALL
SELECT now(), 'C08', 'Consistency',
       'Customers without exactly one train/test order as their last order', 'error',
       (SELECT count(*)
        FROM  (SELECT user_id
               FROM   core.orders
               GROUP  BY user_id
               HAVING count(*) FILTER (WHERE eval_set <> 'prior') <> 1
                  OR  max(order_number) <> max(order_number) FILTER (WHERE eval_set <> 'prior')
              ) AS t), 0

UNION ALL
SELECT now(), 'C09', 'Consistency',
       'Rows where reordered disagrees with the customer''s purchase history', 'error',
       (WITH purchases AS (
            SELECT op.reordered,
                   ROW_NUMBER() OVER (PARTITION BY o.user_id, op.product_id
                                      ORDER BY o.order_number) AS nth_purchase
            FROM   core.order_products op
            JOIN   core.orders o ON o.order_id = op.order_id)
        SELECT count(*) FROM purchases
        WHERE  (nth_purchase = 1 AND reordered = 1)
           OR  (nth_purchase > 1 AND reordered = 0)), 0

UNION ALL
SELECT now(), 'C10', 'Consistency',
       'Aisles that belong to more than one department', 'error',
       (SELECT count(*)
        FROM  (SELECT aisle_id FROM core.products
               GROUP  BY aisle_id
               HAVING count(DISTINCT department_id) > 1) AS t), 0

-- ---------------------------------------------------------------------
-- Validity and uniqueness: are values acceptable and unique?
-- ---------------------------------------------------------------------
UNION ALL
SELECT now(), 'C11', 'Validity',
       'Customers with fewer than 4 orders (Kaggle sample has 4 to 100)', 'error',
       (SELECT count(*)
        FROM  (SELECT user_id FROM core.orders
               GROUP  BY user_id HAVING count(*) < 4) AS t), 0

UNION ALL
SELECT now(), 'C12', 'Validity',
       'Product names that are empty or have leading/trailing spaces', 'error',
       (SELECT count(*) FROM core.products
        WHERE  product_name = '' OR product_name <> btrim(product_name)), 0

UNION ALL
SELECT now(), 'C13', 'Uniqueness',
       'Extra products whose name repeats another name when case is ignored', 'warning',
       (SELECT count(*) - count(DISTINCT lower(product_name)) FROM core.products), 0

UNION ALL
SELECT now(), 'C14', 'Integrity',
       'Constraints in schema core that are not validated', 'error',
       (SELECT count(*) FROM pg_constraint
        WHERE  connamespace = 'core'::regnamespace AND NOT convalidated), 0

-- ---------------------------------------------------------------------
-- Profile: facts to know and report (no right or wrong value)
-- ---------------------------------------------------------------------
UNION ALL
SELECT now(), 'P01', 'Profile', 'Products never ordered', 'info',
       (SELECT count(*) FROM core.products p
        WHERE  NOT EXISTS (SELECT 1 FROM core.order_products op
                           WHERE op.product_id = p.product_id)), NULL

UNION ALL
SELECT now(), 'P02', 'Profile', 'Products in the placeholder department "missing"', 'info',
       (SELECT count(*) FROM core.products p
        JOIN   core.departments d ON d.department_id = p.department_id
        WHERE  d.department = 'missing'), NULL

UNION ALL
SELECT now(), 'P03', 'Profile', 'Orders with days_since_prior_order = 30 (capped: 30 or more)', 'info',
       (SELECT count(*) FROM core.orders WHERE days_since_prior_order = 30), NULL

UNION ALL
SELECT now(), 'P04', 'Profile', 'Orders placed on the same day as the previous one (days = 0)', 'info',
       (SELECT count(*) FROM core.orders WHERE days_since_prior_order = 0), NULL;

COMMIT;

-- ---------------------------------------------------------------------
-- Report: the latest run
-- ---------------------------------------------------------------------
SELECT check_id, category, description, actual, expected,
       CASE WHEN expected IS NULL        THEN 'INFO'
            WHEN actual = expected       THEN 'PASS'
            WHEN severity = 'warning'    THEN 'WARN'
            ELSE 'FAIL'
       END AS status
FROM   quality.check_results
WHERE  run_at = (SELECT max(run_at) FROM quality.check_results)
ORDER  BY check_id;
