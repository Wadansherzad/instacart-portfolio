# Power BI report: model, measures and pages (Chapter 9)

Build specification for `powerbi/instacart_report.pbix`. The data comes from the 12 views in the PostgreSQL schema
`reporting`, built by `sql/06_powerbi_views.sql`. Every **check value** below was computed in SQL from the same views on
the test server (2026-12-10) and agrees with `docs/ANALYSIS_FINDINGS.md`. If a visual shows a different number, stop
and compare the measure with this file.

The DAX was tested in the finished report: the visible values on all 10 pages were compared with the check values below.

## 1. Connection

- Power BI Desktop → **Get data → PostgreSQL database**. Server `localhost:5432`, database `instacart`,
  Data Connectivity mode **Import**. Sign in with the database user and password (stored by Power BI on this PC, not in
  the .pbix file).
- In the Navigator, tick the 12 views of schema `reporting` (not `core`, not `reporting_base`). Select **Transform
  Data**, then rename each query to the view name without `reporting.` if Power BI added that prefix.
- Why Import: the data is a fixed 2017 snapshot; reading all 12 views takes about 2 seconds.

## 2. Tables

| Table | Rows | Grain (one row = ...) | Role |
|---|---:|---|---|
| dim_department | 21 | department | filter |
| dim_product | 49,688 | product (with its counts: items, reorders, first_in_cart, expected_first) | filter + numbers |
| dim_day | 7 | day 0–6 (`Day 0` ... `Day 6`, no weekday names) | filter |
| dim_hour | 24 | hour 0–23, with `hour_label` and `day_part` | filter |
| dim_customer | 206,209 | customer, with features and segment | filter + numbers |
| fact_order_time | 168 | day × hour: orders (all 3,421,083) | numbers |
| fact_department_time | 3,528 | department × day × hour: items, reorders | numbers |
| fact_cart_position | 231 | department × cart position (11 = 11th or later) | numbers |
| fact_basket_size | 113 | basket size: orders (3,346,083 orders with products) | numbers, standalone |
| fact_lifecycle | 177 | order number × customer group | numbers, standalone |
| fact_product_rules | 24,788 | rule "if product_id then then_product_id" (each pair in both directions) | numbers |
| quality_summary | 18 | quality check of the latest Chapter 5 run | data notes, standalone |

## 3. Relationships (Model view)

All are **one-to-many, single direction** (filter flows from the `1` side to the `*` side).

| From (1) | To (*) |
|---|---|
| dim_department[department_id] | dim_product[department_id] |
| dim_department[department_id] | fact_department_time[department_id] |
| dim_department[department_id] | fact_cart_position[department_id] |
| dim_day[order_dow] | fact_order_time[order_dow] |
| dim_day[order_dow] | fact_department_time[order_dow] |
| dim_hour[order_hour_of_day] | fact_order_time[order_hour_of_day] |
| dim_hour[order_hour_of_day] | fact_department_time[order_hour_of_day] |
| dim_product[product_id] | fact_product_rules[product_id] |

No relationship: dim_customer, fact_basket_size, fact_lifecycle, quality_summary (each answers its own question).
Delete any relationship Power BI detects automatically that is not in this list.

Settings after loading:
- Hide the key columns in the fact tables (`department_id`, `order_dow`, `order_hour_of_day`, `product_id`).
- Set **Summarization = Don't summarize** for number columns that are labels, not amounts: `basket_size`,
  `order_number`, `cart_position`, `user_id`, `product_id`, `then_product_id`.
- No sorting step is needed: `hour_label` has two digits (00:00 ... 23:00) and `day_label` is Day 0 ... Day 6.

## 4. Measures

Create an empty table for the measures: **Home → Enter data**, name it `Measures`, load it, then add the measures
there (right-click → New measure). Format: whole numbers with thousands separator; rates as percentage with 1 decimal.

### Volume and overview
```DAX
Total Orders = SUM ( fact_order_time[orders] )                          -- 3,421,083
Orders with products = SUM ( fact_basket_size[orders] )           -- 3,346,083
Total Items = SUM ( dim_product[items] )                                -- 33,819,106
Total Reorders = SUM ( dim_product[reorders] )
Reorder rate = DIVIDE ( [Total Reorders], [Total Items] )                     -- 59.0%
Customers = COUNTROWS ( dim_customer )                            -- 206,209
Products ordered = CALCULATE ( COUNTROWS ( dim_product ), dim_product[items] > 0 )   -- 49,685

Avg basket size =
DIVIDE (
    SUMX ( fact_basket_size, fact_basket_size[basket_size] * fact_basket_size[orders] ),
    [Orders with products]
)                                                                 -- 10.11

Median basket size =
VAR half = [Orders with products] / 2
RETURN
    MINX (
        FILTER (
            ALL ( fact_basket_size[basket_size] ),
            VAR size = fact_basket_size[basket_size]
            RETURN
                CALCULATE ( SUM ( fact_basket_size[orders] ), fact_basket_size[basket_size] <= size ) >= half
        ),
        fact_basket_size[basket_size]
    )                                                             -- 8

Share of items =
DIVIDE ( [Total Items], CALCULATE ( [Total Items], REMOVEFILTERS ( dim_product ), REMOVEFILTERS ( dim_department ) ) )
```

### Shopping times
```DAX
Share of orders =
DIVIDE ( [Total Orders], CALCULATE ( [Total Orders], REMOVEFILTERS ( dim_day ), REMOVEFILTERS ( dim_hour ) ) )

Timed items = SUM ( fact_department_time[items] )

Share days 0-1 =
DIVIDE ( CALCULATE ( [Timed items], dim_day[order_dow] IN { 0, 1 } ), [Timed items] )

Days 0-1 vs all items (pp) =
( [Share days 0-1] - CALCULATE ( [Share days 0-1], REMOVEFILTERS ( dim_department ) ) ) * 100

Share evening =
DIVIDE ( CALCULATE ( [Timed items], dim_hour[day_part] = "4 Evening (18-23)" ), [Timed items] )

Evening vs all items (pp) =
( [Share evening] - CALCULATE ( [Share evening], REMOVEFILTERS ( dim_department ) ) ) * 100
```
On pages with a day or hour slicer, use `Timed items` (from fact_department_time), not `Total Items`: `Total Items` comes from dim_product, which has no link to dim_day or dim_hour, so it does not react to those slicers.
`REMOVEFILTERS ( dim_department )` is the DAX version of SQL's `sum(...) OVER ()`: the comparison value for all
departments. Format the two "(pp)" measures as decimal numbers with 1 decimal, not as percentages.

### Baskets and cart
```DAX
Cart items = SUM ( fact_cart_position[items] )
Cart reorder rate = DIVIDE ( SUM ( fact_cart_position[reorders] ), [Cart items] )
First-in-cart rate = DIVIDE ( SUM ( dim_product[first_in_cart] ), [Total Items] )
First-in-cart index = DIVIDE ( SUM ( dim_product[first_in_cart] ), SUM ( dim_product[expected_first] ) )
```
First-in-cart index: 1.00 = first in the cart as often as chance predicts for its basket sizes (Chapter 7, Q3.5).

### Customers
```DAX
Customer orders = SUM ( dim_customer[orders] )
Share of customers = DIVIDE ( [Customers], CALCULATE ( [Customers], REMOVEFILTERS ( dim_customer ) ) )
Share of orders by customers =
DIVIDE ( [Customer orders], CALCULATE ( [Customer orders], REMOVEFILTERS ( dim_customer ) ) )
Avg orders per customer = AVERAGE ( dim_customer[orders] )
Avg days between orders = AVERAGE ( dim_customer[avg_gap_days] )
Avg customer reorder rate = AVERAGE ( dim_customer[reorder_rate] )
Median customer span (days) = MEDIAN ( dim_customer[span_days] )     -- 151
```
`Avg customer reorder rate` gives every customer the same weight (Chapter 7 segment table). `Reorder rate` gives
every item the same weight. Both are correct; they answer different questions, so do not mix them in one visual.

### Lifecycle
```DAX
LC avg basket = DIVIDE ( SUM ( fact_lifecycle[items] ), SUM ( fact_lifecycle[orders] ) )
LC reorder rate = DIVIDE ( SUM ( fact_lifecycle[reorders] ), SUM ( fact_lifecycle[items] ) )
LC avg gap (days) = DIVIDE ( SUM ( fact_lifecycle[gap_days_sum] ), SUM ( fact_lifecycle[gap_days_count] ) )
```

### Pairs and data notes
```DAX
Pairs = CALCULATE ( COUNTROWS ( fact_product_rules ), fact_product_rules[is_main_direction] = TRUE () )  -- 12,394
Checks passed = CALCULATE ( COUNTROWS ( quality_summary ), quality_summary[status] = "PASS" )            -- 13
```

## 5. Pages and check values

Every page: title at the top left, a one-line takeaway under it, a footnote with the limits that apply.

| # | Page | Visuals (fields → measures) | Check values |
|---|---|---|---|
| 1 | Executive overview | Built 2026-12-11. Left column: 7 cards (Total Orders, Orders with products, Total Items, Customers, Products ordered, Reorder rate, Avg basket size). 2 × 2 grid: Bar dim_department[department] × Share of items (top 10); Column dim_hour[hour_label] × Share of orders; Clustered bar dim_customer[segment] × Share of customers + Share of orders by customers; text box "Key findings" (4 points from ANALYSIS_FINDINGS.md). No slicers (cards from fact_order_time and dim_customer do not react to departments). Page navigator under the title (2026-12-15): 9 buttons, Product deep-dive is hidden; pages 2, 3 and 5-10 have an Overview button (action Page navigation), page 4 keeps its Back button; both tested. Key findings text corrected 2026-12-15: 65% of orders are between 09:00 and 16:59 (64.9%), not 17:59 (71.6%). | 3,421,083 · 3,346,083 · 33,819,106 · 206,209 · 49,685 · 59.0% · 10.11. Produce 29.2%, dairy eggs 16.7%. Hour 10:00 = 8.4%. Frequent routine 33.4% / 61.7% |
| 2 | Shopping times | Built 2026-12-11. Matrix heatmap: rows dim_hour[hour_label] (sorted by hour), columns dim_day[day_label], values Total Orders, background gradient white → brown (totals not coloured). Title "Orders by hour and day (darker = more orders)"; small row padding and font so that all 24 hours are visible without scrolling. Column: dim_hour[day_part] × Share of orders. Table: department, Share days 0-1, Days 0-1 vs all items (pp), Evening vs all items (pp); visual filter Top N = Bottom 10 by Days 0-1 vs all items (pp); totals off; (pp) format string `+0.0;-0.0;0.0` (typed into the Measure tools format box). | Busiest cell Day 1, 10:00 = 55,671. Last row 23:00 = 40,043; total 3,421,083. Day 0 17.6%, day 1 17.2%. Day parts: night 1.8%, morning 33.1%, afternoon 47.3%, evening 17.8%. Alcohol 24.7%, −12.0 pp, −3.1 pp; next lowest pets −4.2 pp |
| 3 | Departments & aisles | Built 2026-12-12 (page duplicated from page 2 for the same title/footnote layout). Left: Bar department × Total Items (all 21, sorted descending, labels in millions), Reorder rate + Share of items in tooltip. Top right: Scatter, department in Values, x = Share of items (log scale), y = Reorder rate, category labels on, Y constant line 0.59 named "All items 59.0%" (label text = Name). In this Power BI version the line is in Format pane → Reference line (no separate Analytics pane). Bottom right: Decomposition tree, Analyze Total Items, Explain by department → aisle → product_name, saved open at produce → fresh fruits. | Dairy eggs reorder 67.0%, personal care 32.2%, pantry 34.7%. Fresh fruits 11.2% of items. Tree: 33,819,106 → produce 9,888,378 → fresh fruits 3,792,661 → Banana 491,291, Bag of Organic Bananas 394,930, Organic Strawberries 275,577 |
| 4 | Product deep-dive (drill-through) | Built 2026-12-12; drill-through tested from the page 3 decomposition tree (Organic Strawberries). Table: Don't summarize on the 3 numbers, totals off, confidence 3 decimals, Top N **12** by Sum of confidence on then_product_name (title "Top 12 ..."; table widened to fill the page), headers renamed (Also in the basket, Orders together, Confidence, Lift), footnote defines confidence and lift. Drill-through field dim_product[product_name]. Cards: Total Items, Reorder rate, First-in-cart rate, First-in-cart index (4th card added 2026-12-12). Back button top right. Table: fact_product_rules then_product_name, orders_together, confidence, lift (top 10 by confidence). | Banana: 491,291 items, 84.5%, 23.5%, index 2.24 (checked with pandas on the raw CSVs 2026-12-12). Top rule: Organic Strawberries, 58,330 orders, confidence 0.119, lift 1.44; row 10 Organic Hass Avocado 32,169, 0.066, lift 0.99; row 12 Seedless Red Grapes 25,756, 0.052, 2.02 (Banana has 1,146 rules). Organic Strawberries: 275,577 · 77.8% · 10.5% · 1.04; rows 1 Bag of Organic Bananas 64,702, 0.235, 1.99 … 10 Organic Cucumber 17,587, 0.064, 2.51; 11–12 Organic Yellow Onion and Large Lemon, both 17,322 (exact tie), 0.063 |
| 5 | Reorder & loyalty | Built 2026-12-12 (duplicated from page 3; table titled "Most reordered products (1,000+ items)", headers renamed, totals off; bar chart titled "Aisles with the highest reorder rate (top 15 of 134)", data labels, reference line 0.59 "All items 59.0%"; visual titles left-aligned). Table: product_name, aisle, Total Items, Reorder rate, visual filter Total Items ≥ 1,000 (5,237 products), sorted by Reorder rate. Bar: aisle × Reorder rate (top 15). | Top: Half And Half Ultra Pasteurized 86.1%. Top 10 range 84.1%–86.1%; 8 of 10 are milk or cream (plus Ultra-Purified Water, Banana). The table shows **5,236** rows, not 5,237: Power BI groups text case-insensitively, so "American Cheese Slices" (1,302) and "American Cheese slices" (1,749) become one row (checked with pandas 2026-12-12; product_id count with 1,000+ items stays 5,237). Aisles (134): milk 78.2%, water seltzer sparkling water 73.0%, fresh fruits 71.9%, eggs 70.6%, soy lactosefree 69.2%; 13th soft drinks 63.93%, 14th packaged vegetables fruits 63.93% (differ only in the 4th decimal), 15th white wines 63.2%; lowest spices seasonings 15.3% |
| 6 | Customer segments | Built 2026-12-13. Headers: Avg days between orders, Avg reorder rate ("Avg" kept on purpose: separates the customer-weighted 0.497 from the item-weighted Reorder rate 59.0%). Scatter: reference lines X = 15 "15 days (median)", Y = 0.5 "0.50 (median)", axes 0-30 and 0-1, subtitle off. (Table built 2026-12-12, all values checked incl. total row "All customers" 206,209 · 16.6 · 15.4 · 0.497 from raw CSVs; measures Avg orders per customer, Avg days between orders, Avg customer reorder rate created then). Table: dim_customer[segment], Customers, Share of customers, Share of orders by customers, Avg orders per customer, Avg days between orders, Avg customer reorder rate. Scatter: segment, x = Avg days between orders, y = Avg customer reorder rate, size = Customers. | Frequent routine 68,881 · 33.4% · 61.7% · 30.6 · 9.3 · 0.682. Occasional explorer 63,912 · 31.0% · 13.9% |
| 7 | Basket composition | Built 2026-12-14. Column chart filtered basket_size <= 50 (3,243 orders above 50 = 0.1% not shown), continuous axis, line "Median 8 items"; size 1 = 163,593, peak size 5 = 237,225. Line chart uses **Cart reorder rate** (Reorder rate reads dim_product, which has no link to fact_cart_position: it gave a flat 59.0%, a mistake found and fixed while building); Cart items + Cart reorder rate created 2026-12-14; Y axis 0-0.8, line 0.59. Bar chart all 21 departments, line 1 "Chance = 1.00". Column: fact_basket_size[basket_size] × Orders with products. Cards: Avg basket size, Median basket size. Line: fact_cart_position[cart_position] × Cart reorder rate. Bar: department × First-in-cart index. | Avg 10.11, median 8, max size 145. Cart reorder 67.9% (1st), 55.1% (10th), 50.1% (11+). Index alcohol 1.27, beverages 1.25, canned goods 0.70 |
| 8 | Product affinity | Built 2026-12-15 (screenshots checked: card, table, scatter). Card: Pairs (interactions from table and scatter set to None). Table "Products most often bought together" (visual filter is_main_direction = True, Don't summarize, totals off): dim_product[product_name] = Product A, then_product_name = Product B, orders_together, support (%), lift. Confidence left out on purpose: it depends on direction and Product A is only the lower product_id; page 4 shows it. Scatter "Frequent pairs are rarely the strongest" (is_main_direction = True comes from the page filter): Values = calculated column fact_product_rules[Pair] = RELATED ( dim_product[product_name] ) & " + " & fact_product_rules[then_product_name]; x = orders_together, y = lift, both axes log, reference line 1 "Chance = 1.00". Power BI draws a subset of the 12,394 dots (its own message, seen 2026-12-15); footnote should say so. No brand column exists, so the takeaway says "flavours of similar products", not "same brand". | 12,394 pairs. Most frequent: Bag of Organic Bananas + Organic Hass Avocado, 64,761, support 1.94%, lift 2.48. Highest lift 756.55 (two Oh My Yog! yogurts, 1,530 orders). Lowest 0.02 (Bag of Organic Bananas + Banana, 1,204) |
| 9 | Customer lifecycle | Built 2026-12-15 (screenshot checked; small polish given: histogram X axis Categorical, alignment, histogram → card interaction None, footnote wording "groups with fewer than 50 orders"). Slicer: fact_lifecycle[customer_group], tiles, single select, saved on 50-100 orders. Page filter order_number <= 50. Lines: order_number × LC avg gap (days) (Y 0-20), LC reorder rate (Y 0-1), LC avg basket (Y 0-15). Histogram: dim_customer[span_days] in bins of 30 days × Customers, title "(all customers)" because the slicer does not reach dim_customer. Card: Median customer span (days). | All groups: gap at order 2 = 15.3. Only "50-100 orders" (11,464 customers): gap 6.3 (order 2) → 5.1 (order 50); reorder 0.284 → 0.666 (10) → 0.819 (50); basket 11.03 (1) → 10.23 (50). Median span 151; bins: 0 = 4,844, 60 = 29,568 (highest), 330 = 14,705, 360 = 8,643 (only 360-365) |
| 10 | Data notes & methodology | Built 2026-12-15 (screenshot checked, all 18 rows). Left: table "Data quality checks", quality_summary check_id, description, actual, expected, status (Don't summarize, sorted by check_id, totals off, thousands separator). Right: card Checks passed, text boxes Definitions (8 terms) and Limitations (6 points). No page filters: is_main_direction and order_number came with the page copy and were not needed. | Card 13. 18 rows: 13 PASS, 1 WARN (C13: 100, expected 0), 4 INFO (P01 3, P02 1,258, P03 369,323, P04 67,755; expected empty). C04 206,209 in both columns |

Limitations to show on the pages where they apply: no calendar dates and no weekday names (pages 2, 9); no prices
(page 1); test orders have no products (pages 1, 7); days between orders capped at 30 (pages 6, 9); customers have
4–100 orders (page 6); lift is association, not cause (page 8).
