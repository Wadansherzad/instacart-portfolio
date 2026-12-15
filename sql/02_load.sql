/* =====================================================================
   02_load.sql  |  Instacart portfolio, Chapter 4: Loading the data
   ---------------------------------------------------------------------
   Loads the six CSV files from data/raw into the core tables.

     Step 1  staging: one text-only table per CSV file, filled with \copy
     Step 2  core:    cast and insert into the typed tables, parents first,
                      in ONE transaction (all or nothing)
     Step 3  checks:  row counts against the numbers measured in Chapter 2
     Step 4  ANALYZE: refresh the statistics the query planner uses
     Step 5  remove the staging tables (the CSV files remain the raw source)

   Requirements: sql/01_schema.sql has been run.
   Run from the project folder (the \copy paths are relative to it):
     psql -U postgres -h localhost -d instacart -f sql/02_load.sql

   Re-runnable: core tables are emptied (TRUNCATE) before loading.
   ===================================================================== */

\set ON_ERROR_STOP on
\timing on

-- ---------------------------------------------------------------------
-- Step 1: staging tables (every column TEXT, same order as the CSV header)
-- ---------------------------------------------------------------------
DROP SCHEMA IF EXISTS staging CASCADE;
CREATE SCHEMA staging;

CREATE UNLOGGED TABLE staging.departments (department_id text, department text);
CREATE UNLOGGED TABLE staging.aisles      (aisle_id text, aisle text);
CREATE UNLOGGED TABLE staging.products    (product_id text, product_name text,
                                           aisle_id text, department_id text);
CREATE UNLOGGED TABLE staging.orders      (order_id text, user_id text, eval_set text,
                                           order_number text, order_dow text,
                                           order_hour_of_day text, days_since_prior_order text);
CREATE UNLOGGED TABLE staging.order_products_prior (order_id text, product_id text,
                                                    add_to_cart_order text, reordered text);
CREATE UNLOGGED TABLE staging.order_products_train (order_id text, product_id text,
                                                    add_to_cart_order text, reordered text);

\copy staging.departments          FROM 'data/raw/departments.csv'           WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.aisles               FROM 'data/raw/aisles.csv'                WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.products             FROM 'data/raw/products.csv'              WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.orders               FROM 'data/raw/orders.csv'                WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.order_products_prior FROM 'data/raw/order_products__prior.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')
\copy staging.order_products_train FROM 'data/raw/order_products__train.csv' WITH (FORMAT csv, HEADER true, ENCODING 'UTF8')

-- The CSV files are UTF-8 (e.g. product 33110: 9” Ultra Strong Designer Paper Plates).
-- ENCODING 'UTF8' says so explicitly; otherwise psql assumes the terminal's encoding
-- (WIN1252 in Windows PowerShell) and stops at the first non-ASCII character.

-- ---------------------------------------------------------------------
-- Step 2: staging -> core, parents before children, all or nothing
-- ---------------------------------------------------------------------
BEGIN;

TRUNCATE core.order_products, core.orders, core.customers,
         core.products, core.aisles, core.departments;

INSERT INTO core.departments (department_id, department)
SELECT department_id::smallint, department
FROM   staging.departments;

INSERT INTO core.aisles (aisle_id, aisle)
SELECT aisle_id::smallint, aisle
FROM   staging.aisles;

INSERT INTO core.products (product_id, product_name, aisle_id, department_id)
SELECT product_id::integer, product_name, aisle_id::smallint, department_id::smallint
FROM   staging.products;

INSERT INTO core.customers (user_id)
SELECT DISTINCT user_id::integer
FROM   staging.orders;

-- order_hour_of_day: '08' -> 8.  days_since_prior_order: '15.0' -> 15 via numeric;
-- empty fields were already read as NULL by \copy (CSV format), and NULL casts to NULL.
INSERT INTO core.orders (order_id, user_id, eval_set, order_number, order_dow,
                         order_hour_of_day, days_since_prior_order)
SELECT order_id::integer, user_id::integer, eval_set, order_number::smallint,
       order_dow::smallint, order_hour_of_day::smallint,
       days_since_prior_order::numeric::smallint
FROM   staging.orders;

-- order_products (33.8 million rows): remove its key and foreign keys first and add them back
-- after the insert. One check over all rows at the end is about 3x faster than checking
-- row by row (measured: about 1 minute instead of 3.5). Inside this transaction nothing is
-- lost: if anything fails, ROLLBACK also restores the three constraints.
ALTER TABLE core.order_products
    DROP CONSTRAINT order_products_pk,
    DROP CONSTRAINT order_products_order_id_fkey,
    DROP CONSTRAINT order_products_product_id_fkey;

INSERT INTO core.order_products (order_id, product_id, add_to_cart_order, reordered, source)
SELECT order_id::integer, product_id::integer, add_to_cart_order::smallint,
       reordered::smallint, 'prior'
FROM   staging.order_products_prior
UNION ALL
SELECT order_id::integer, product_id::integer, add_to_cart_order::smallint,
       reordered::smallint, 'train'
FROM   staging.order_products_train;

ALTER TABLE core.order_products
    ADD CONSTRAINT order_products_pk PRIMARY KEY (order_id, product_id);
ALTER TABLE core.order_products
    ADD CONSTRAINT order_products_order_id_fkey
        FOREIGN KEY (order_id) REFERENCES core.orders (order_id),
    ADD CONSTRAINT order_products_product_id_fkey
        FOREIGN KEY (product_id) REFERENCES core.products (product_id);

COMMIT;

-- ---------------------------------------------------------------------
-- Step 3: row counts against the numbers measured in Chapter 2
-- ---------------------------------------------------------------------
SELECT t.table_name, t.actual, t.expected,
       CASE WHEN t.actual = t.expected THEN 'OK' ELSE 'MISMATCH' END AS status
FROM (
    SELECT 'departments' AS table_name, (SELECT count(*) FROM core.departments) AS actual,
           21 AS expected
    UNION ALL SELECT 'aisles',         (SELECT count(*) FROM core.aisles),         134
    UNION ALL SELECT 'products',       (SELECT count(*) FROM core.products),       49688
    UNION ALL SELECT 'customers',      (SELECT count(*) FROM core.customers),      206209
    UNION ALL SELECT 'orders',         (SELECT count(*) FROM core.orders),         3421083
    UNION ALL SELECT 'order_products', (SELECT count(*) FROM core.order_products), 33819106
) AS t;

-- ---------------------------------------------------------------------
-- Step 4: statistics for the query planner
-- ---------------------------------------------------------------------
ANALYZE core.departments, core.aisles, core.products,
        core.customers, core.orders, core.order_products;

-- ---------------------------------------------------------------------
-- Step 5: remove the staging layer (no longer needed; the CSVs stay in data/raw)
-- ---------------------------------------------------------------------
DROP SCHEMA staging CASCADE;
