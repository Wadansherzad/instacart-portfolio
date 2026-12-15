# Instacart Market Basket Analysis: Project Plan

Portfolio project built with **PostgreSQL, Python and Power BI** on the Instacart Online Grocery Shopping Dataset 2017
(~3.4M orders, ~206K customers, ~33.8M order-product rows, ~49.7K products).

## Known data limitations (state these in the README)
- No calendar dates: orders only carry day of week, hour of day and days since the customer's previous order.
  A relative per-customer timeline can be derived by summing `days_since_prior_order`; no dates are invented.
- No prices, so no revenue metrics. Analysis focuses on volume, behaviour, loyalty and product affinity.
- `days_since_prior_order` is capped at 30 in the source data (values of 30 mean "30 or more").
- The 75,000 `test` orders have no product rows (Kaggle hidden set): used for timing analysis only, excluded from
  product and basket analysis.
- `order_dow` 0–6: the mapping to weekday names is not documented; any weekday label is an assumption.
- Every customer has 4 to 100 orders (Kaggle sample): no 1–3-order customers, so segments describe repeat customers only.

## Business questions
1. When do customers shop (day × hour), and does it differ by department?
2. Which departments, aisles and products drive volume, and which are reordered most?
3. How large are baskets, and what is added to the cart first?
4. Which customer segments exist by order frequency and reorder behaviour?
5. Which products are bought together (support, confidence, lift)?
6. How does behaviour change over a customer's lifecycle (1st order vs 10th vs 50th)?

## Chapters (each has a learning PDF in `Learning chapters/Instacart portfolio`)
| # | Chapter | Main outputs |
|---|---|---|
| 1 | Setup: PostgreSQL & pgAdmin | Working server, `instacart` database |
| 2 | Understanding the data | Data dictionary, grain per table, ERD |
| 3 | Schema design | `sql/01_schema` |
| 4 | Loading ~37M rows | `sql/02_load`, load log |
| 5 | Data quality checks | `sql/03_quality_checks`, findings log |
| 6 | Indexing & performance | `sql/04_indexes`, `sql/04_performance_tests`, performance log |
| 7 | SQL analysis | `sql/05_analysis` (questions 1–4 and 6), results in `reports/analysis`, `docs/ANALYSIS_FINDINGS.md` |
| 8 | Python analysis & market basket | `python/` (db.py, market_basket.py for question 5, make_charts.py), `reports/analysis/q5_*`, 7 charts in `reports/figures` |
| 9 | Power BI | `sql/06_powerbi_views`, data model, DAX, 10 pages |
| 10 | GitHub release | README, screenshots, findings |

## Power BI report (10 pages)
1. Executive overview: KPI cards, top departments, reorder rate, basket size
2. Shopping time patterns: day × hour heatmap, peak-hour analysis by department
3. Departments & aisles: volume, share, reorder rate, decomposition tree
4. Product deep-dive: drill-through page per product
5. Reorder & loyalty: reorder rate by product/aisle, first-time vs repeat items
6. Customer segments: frequency/recency-style segments, segment profiles
7. Basket composition: basket size distribution, add-to-cart position
8. Product affinity: top product pairs with support, confidence, lift
9. Customer lifecycle: behaviour by order number and derived customer day
10. Data notes & methodology: definitions, limitations, data quality summary

Power BI imports **aggregated views** from PostgreSQL rather than 33M raw rows (explained in Chapter 9).
