# Instacart Dataset Inventory

Source: *The Instacart Online Grocery Shopping Dataset 2017* (Kaggle competition `instacart-market-basket-analysis`).
Original zip kept in `data/archive/`, CSVs extracted to `data/raw/`. Files profiled on 2026-12-10 with awk/Python;
row counts exclude the header. No source file was changed.

## Files
| File | Rows | Size | Grain (one row = …) | Key |
|---|---:|---:|---|---|
| `aisles.csv` | 134 | 3 KB | one aisle | `aisle_id` |
| `departments.csv` | 21 | <1 KB | one department | `department_id` |
| `products.csv` | 49,688 | 2 MB | one product | `product_id` |
| `orders.csv` | 3,421,083 | 109 MB | one order | `order_id` |
| `order_products__prior.csv` | 32,434,489 | 578 MB | one product in one prior order | (`order_id`, `product_id`) |
| `order_products__train.csv` | 1,384,617 | 25 MB | one product in one train order | (`order_id`, `product_id`) |

Total: about **37.3 million rows** (37,290,032), 713 MB uncompressed. All files are UTF-8, comma-separated, LF line endings.

## Relationships
```
departments 1──* products *──1 aisles
products 1──* order_products (prior + train) *──1 orders *──1 user_id (no users table)
```
`user_id` exists only in `orders`; a customer table must be derived (Chapter 3).

## Columns
| Table | Column | Type (observed) | Notes |
|---|---|---|---|
| orders | `order_id` | integer | unique (0 duplicates) |
| orders | `user_id` | integer | 206,209 distinct customers; each has **4 to 100 orders** (Kaggle sample) |
| orders | `eval_set` | text | `prior` 3,214,874 · `train` 131,209 · `test` 75,000 |
| orders | `order_number` | integer | 1–100; sequence of the order for that customer; no gaps (1, 2, 3 …). Each customer has exactly one train or test order, and it is their last |
| orders | `order_dow` | integer | 0–6 day of week; weekday mapping not documented (assumption needed) |
| orders | `order_hour_of_day` | text → integer | 0–23, stored zero-padded (`08`) |
| orders | `days_since_prior_order` | decimal → integer | 0–30, written as `15.0`; empty for each customer's first order (206,209 rows); **30 means "30 or more"** (369,323 rows) |
| order_products | `order_id` | integer | FK → orders |
| order_products | `product_id` | integer | FK → products |
| order_products | `add_to_cart_order` | integer | position in cart: 1–145 (prior), 1–80 (train) |
| order_products | `reordered` | 0/1 | 1 = customer bought this product before. Rate: 58.97% prior, 59.86% train |
| products | `product_name` | text | 3,220 names contain commas (quoted in CSV); 318 contain non-ASCII characters |
| products | `aisle_id`, `department_id` | integer | all match a lookup row (0 orphans) |

## Findings that affect the analysis
1. **`test` orders have no products.** The 75,000 test orders were Kaggle's hidden answers. They are useful for
   timing patterns only; exclude them from any product or basket analysis.
2. **prior vs train is a Kaggle split, not a business concept.** For analysis we combine both into one
   `order_products` table (33.8M rows) and keep a column saying where each row came from.
3. **Placeholder categories:** aisle 100 `missing`, aisle 6 `other`, department 21 `missing` (1,258 products),
   department 2 `other` (548 products). Aisle 100 = department 21 and aisle 6 = department 2 (same products). Report them, don't silently drop them.
4. **Capped and empty days:** `days_since_prior_order` is NULL for first orders (expected) and capped at 30.
   Averages of this column understate true gaps; use medians or treat 30 as "30+".
5. **No dates, no prices** (see README): no revenue or calendar trends; a relative per-customer timeline can be
   built by summing `days_since_prior_order`.
6. 11 products never appear in prior orders (49,677 of 49,688); 8 of them appear in train orders, so after combining
   prior + train only **3 products have no orders at all**.
7. **Only customers with 4–100 orders are included.** There are no 1–3-order customers, so segments describe repeat
   customers only and churn after the first order cannot be measured.
8. Pre-checked with pandas on 2026-12-10 (to be repeated in SQL in Chapter 5): 0 duplicate (`order_id`, `product_id`)
   pairs; 0 order_products rows with an unknown `order_id` or `product_id`; `add_to_cart_order` has no gaps (1, 2, 3 …)
   in any order; prior rows belong only to prior orders and train rows only to train orders. Mean basket size:
   10.09 products (prior), 10.55 (train).

## Loading notes for PostgreSQL (Chapter 4)
- `order_hour_of_day` `08` and `days_since_prior_order` `15.0` load cleanly as INTEGER only after casting; load to a
  text/numeric staging column first, or use NUMERIC then convert.
- `products.csv` needs proper CSV quoting (`\copy ... WITH (FORMAT csv, HEADER true)`), because of commas in names.
- `order_products__prior.csv` (578 MB) should be loaded with `\copy`, not pgAdmin's import dialog.
