# Data quality findings

Results of `sql/03_quality_checks.sql` on the loaded `core` tables (PostgreSQL 19), and what each finding
means for the analysis. Every run is stored in `quality.check_results`.

## How quality is assured (three layers)
1. **Before loading** (Chapter 2): the CSV files were profiled with pandas; see `DATASET_INVENTORY.md`.
2. **During loading** (Chapters 3–4): primary keys, foreign keys, UNIQUE and CHECK constraints reject any
   duplicate key, orphan row or out-of-range value. Row counts are compared with the CSV counts (`LOAD_LOG.md`).
3. **After loading** (Chapter 5): 18 checks for rules that constraints cannot express (rules across many rows
   or tables) plus profile values.

## Results

| ID | Category | Check | Actual | Expected | Status |
|---|---|---|---:|---:|---|
| C01 | Completeness | Tables whose row count differs from the source CSV count | 0 | 0 | PASS |
| C02 | Completeness | Prior/train orders without any product rows | 0 | 0 | PASS |
| C03 | Completeness | Test orders that have product rows | 0 | 0 | PASS |
| C04 | Completeness | Orders with empty days_since_prior_order (= one first order per customer) | 206,209 | 206,209 | PASS |
| C05 | Consistency | order_products.source differs from orders.eval_set | 0 | 0 | PASS |
| C06 | Consistency | Orders whose add_to_cart_order is not 1, 2, 3 … without gaps or repeats | 0 | 0 | PASS |
| C07 | Consistency | Customers whose order_number is not 1, 2, 3 … without gaps | 0 | 0 | PASS |
| C08 | Consistency | Customers without exactly one train/test order as their last order | 0 | 0 | PASS |
| C09 | Consistency | Rows where reordered disagrees with the customer's purchase history | 0 | 0 | PASS |
| C10 | Consistency | Aisles that belong to more than one department | 0 | 0 | PASS |
| C11 | Validity | Customers with fewer than 4 orders | 0 | 0 | PASS |
| C12 | Validity | Product names empty or with leading/trailing spaces | 0 | 0 | PASS |
| C13 | Uniqueness | Extra products whose name repeats another name when case is ignored | 100 | 0 | **WARN** |
| C14 | Integrity | Constraints in schema core that are not validated | 0 | 0 | PASS |
| P01 | Profile | Products never ordered | 3 | | INFO |
| P02 | Profile | Products in the placeholder department "missing" | 1,258 | | INFO |
| P03 | Profile | Orders with days_since_prior_order = 30 (capped: 30 or more) | 369,323 | | INFO |
| P04 | Profile | Orders placed on the same day as the previous one (days = 0) | 67,755 | | INFO |

Run on the project server (PostgreSQL 19.0, `localhost:5432`) on 2026-12-10: all 18 values above
were reproduced exactly (13 PASS, 1 WARN, 4 INFO); the results are stored in `quality.check_results`.
First verified on a PostgreSQL 19 test server with the full data (2026-12-10). The checks were also tested
against deliberately planted errors inside a rolled-back transaction: a changed `source` on order 2 was
reported by C05 (9 rows) and a flipped `reordered` value by C09 (1 row).

## Findings and decisions

### F1 (WARN): 99 product names exist in two or three spellings that differ only in capital letters
- 199 products share 99 lower-case names: 100 "extra" products.
  Example: `Aged Balsamic Vinegar Of Modena` (id 19942, ordered 44 times) and
  `Aged Balsamic Vinegar of Modena` (id 13153, ordered 37 times).
- They have different product ids and the data cannot prove they are the same item (size, brand or
  supplier may differ). One name has three spellings: ids 2038 and 19814 are in beverages → tea, but
  id 5456 (`Green Tea With Ginseng and Honey`) is in deli → lunch meat, most likely a misclassification
  in the source. It is kept as delivered and noted here.
- **Decision:** keep them as separate products; do not merge. Product-level rankings may split such a
  product's volume across two ids. The effect is small (100 of 49,688 products) and is stated in the report.

### F2 (INFO): placeholder categories
- 1,258 products are in department 21 `missing` (aisle 100 `missing`); 548 are in department 2 `other`
  (aisle 6 `other`). **Decision:** report them as their own groups; never drop them silently.

### F3 (INFO): capped and same-day gaps
- 369,323 orders have `days_since_prior_order = 30`, which means "30 or more". Averages of this column are
  therefore too low. **Decision:** use medians and a separate "30+" group.
- 67,755 orders were placed on the same day as the previous order (0 days). This is plausible (a second
  order for forgotten items) and is kept.

### F4 (INFO): 3 products were never ordered
- Real, not an error. They appear with zero volume.

### Confirmed facts that the analysis can rely on
- The `reordered` flag exactly matches each customer's purchase history (C09): 13,863,746 first purchases
  have 0 and 19,955,360 repeat purchases have 1. The reorder rate can be trusted.
- The product hierarchy is clean: every aisle belongs to exactly one department (C10), so
  department → aisle → product drill-down works in Power BI.
- Order sequences and cart positions have no gaps (C06, C07), so "nth order" and "added to cart first"
  analyses are valid.
- Test orders carry no products (C03): they are used for timing analysis only.
