/* =====================================================================
   01_schema.sql  |  Instacart portfolio, Chapter 3: Schema design
   ---------------------------------------------------------------------
   Creates the schema "core" with the six clean, typed tables:
     departments, aisles, products   (lookup / dimension tables)
     customers                       (derived: one row per user_id)
     orders, order_products          (event / fact tables)

   Run in the "instacart" database, for example:
     psql -U postgres -h localhost -d instacart -f sql/01_schema.sql

   WARNING: the script starts with DROP SCHEMA ... CASCADE.
   Running it again deletes every table in "core" and all loaded data.
   That is intended (the database can always be rebuilt from the CSV files),
   but after Chapter 4 the data must then be loaded again.

   Data facts behind the constraints: docs/DATASET_INVENTORY.md
   ===================================================================== */

-- Stop at the first error instead of running the rest of the script.
\set ON_ERROR_STOP on

BEGIN;

DROP SCHEMA IF EXISTS core CASCADE;
CREATE SCHEMA core;
COMMENT ON SCHEMA core IS
  'Clean, typed Instacart tables with keys and checks. Loaded from the raw CSV files in Chapter 4.';

-- ---------------------------------------------------------------------
-- Lookup tables
-- ---------------------------------------------------------------------
CREATE TABLE core.departments (
    department_id  SMALLINT     PRIMARY KEY,
    department     TEXT         NOT NULL UNIQUE
);
COMMENT ON TABLE core.departments IS
  'One row per department (21). department_id 21 = "missing", 2 = "other" (placeholders).';

CREATE TABLE core.aisles (
    aisle_id       SMALLINT     PRIMARY KEY,
    aisle          TEXT         NOT NULL UNIQUE
);
COMMENT ON TABLE core.aisles IS
  'One row per aisle (134). aisle_id 100 = "missing", 6 = "other" (placeholders).';

CREATE TABLE core.products (
    product_id     INTEGER      PRIMARY KEY,
    product_name   TEXT         NOT NULL,
    aisle_id       SMALLINT     NOT NULL REFERENCES core.aisles (aisle_id),
    department_id  SMALLINT     NOT NULL REFERENCES core.departments (department_id)
);
COMMENT ON TABLE core.products IS 'One row per product (49,688).';

-- ---------------------------------------------------------------------
-- Derived customer table (there is no customers file)
-- ---------------------------------------------------------------------
CREATE TABLE core.customers (
    user_id        INTEGER      PRIMARY KEY
);
COMMENT ON TABLE core.customers IS
  'One row per customer (206,209), derived from orders.user_id. Every customer has 4 to 100 orders (Kaggle sample).';

-- ---------------------------------------------------------------------
-- Event tables
-- ---------------------------------------------------------------------
CREATE TABLE core.orders (
    order_id                INTEGER   PRIMARY KEY,
    user_id                 INTEGER   NOT NULL REFERENCES core.customers (user_id),
    eval_set                TEXT      NOT NULL CHECK (eval_set IN ('prior', 'train', 'test')),
    order_number            SMALLINT  NOT NULL CHECK (order_number BETWEEN 1 AND 100),
    order_dow               SMALLINT  NOT NULL CHECK (order_dow BETWEEN 0 AND 6),
    order_hour_of_day       SMALLINT  NOT NULL CHECK (order_hour_of_day BETWEEN 0 AND 23),
    days_since_prior_order  SMALLINT  CHECK (days_since_prior_order BETWEEN 0 AND 30),
    -- A customer cannot have two "3rd orders".
    CONSTRAINT orders_user_order_number_uq UNIQUE (user_id, order_number),
    -- Empty days <=> first order. Both sides are always TRUE or FALSE, never NULL.
    CONSTRAINT orders_first_order_days_ck
        CHECK ((order_number = 1) = (days_since_prior_order IS NULL))
);
COMMENT ON TABLE core.orders IS
  'One row per order (3,421,083). No calendar dates and no prices exist in the source.';
COMMENT ON COLUMN core.orders.eval_set IS
  'Kaggle split: prior (history), train (last order, products known), test (last order, NO product rows: exclude from basket analysis).';
COMMENT ON COLUMN core.orders.order_dow IS
  'Day of week 0-6. The mapping to weekday names is NOT documented: any weekday label is an assumption.';
COMMENT ON COLUMN core.orders.days_since_prior_order IS
  'Days since the previous order. NULL for the first order. CAPPED: 30 means "30 or more".';

CREATE TABLE core.order_products (
    order_id           INTEGER   NOT NULL REFERENCES core.orders (order_id),
    product_id         INTEGER   NOT NULL REFERENCES core.products (product_id),
    add_to_cart_order  SMALLINT  NOT NULL CHECK (add_to_cart_order >= 1),
    reordered          SMALLINT  NOT NULL CHECK (reordered IN (0, 1)),
    source             TEXT      NOT NULL CHECK (source IN ('prior', 'train')),
    CONSTRAINT order_products_pk PRIMARY KEY (order_id, product_id)
);
COMMENT ON TABLE core.order_products IS
  'One row per product in one order (33,819,106) = order_products__prior + order_products__train combined.';
COMMENT ON COLUMN core.order_products.reordered IS
  '1 = the customer bought this product in an earlier order, 0 = first time. AVG(reordered) = reorder rate.';
COMMENT ON COLUMN core.order_products.source IS
  'File the row came from (prior or train). Same value as orders.eval_set; stored here so filtering needs no join.';

COMMIT;

-- ---------------------------------------------------------------------
-- Check: list the tables and their columns that were just created
-- ---------------------------------------------------------------------
SELECT table_name, column_name, data_type, is_nullable
FROM   information_schema.columns
WHERE  table_schema = 'core'
ORDER  BY table_name, ordinal_position;
