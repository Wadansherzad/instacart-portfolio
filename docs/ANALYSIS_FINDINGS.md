# Analysis findings (Chapters 7 and 8)

Answers to the six business questions from `PROJECT_PLAN.md`. Questions 1, 2, 3, 4 and 6 were computed in PostgreSQL
with the scripts in `sql/05_analysis/` (Chapter 7). Question 5 (products bought together: support, confidence, lift)
was computed in Python with `python/market_basket.py` (Chapter 8). Charts for all six: `reports/figures/`
(`python/make_charts.py`).

- How to reproduce: `psql ... -f sql/05_analysis/run_all.sql` writes every result to `reports/analysis/*.txt`.
- All numbers below were first produced on a PostgreSQL 19 test server with the full data, then reproduced on the
  project server (`localhost:5432`, 2026-12-10): all five result files in `reports/analysis/` are identical.
- Data limits that shape every answer: no calendar dates, no prices (volume = number of items, not revenue), weekday
  names for `order_dow` 0–6 are not documented, `days_since_prior_order` is capped at 30, every customer has 4–100 orders.

Terms used:
- **Item:** one product in one order (one row of `core.order_products`). There are no quantities.
- **Reorder rate:** the share of items the customer had bought before (`reordered = 1`).
- **pp:** percentage points (the difference between two percentages).

## Q1: When do customers shop?
Source: `01_shopping_times.sql`. All 3,421,083 orders.

- **Two days dominate.** Days 0 and 1 have 17.6% and 17.2% of orders. Days 2–6 each have 12.5–13.7%.
- **Daytime shopping.** 9:00–16:59 carries 64.9% of orders. Each of those hours has 7.5–8.4% of all orders.
  Midnight to 5:59 has only 1.8% (63,265 orders; corrected 2026-12-10 in Chapter 9 from 1.9%, which came from
  adding rounded hourly shares).
- **The two busy days peak differently.** Day 1 peaks in the morning (10:00 is the busiest slot of the week,
  55,671 orders). Day 0 peaks in the early afternoon (13:00–15:00).
- **Departments barely differ in timing.** The average order hour of all 21 departments lies between 13.3 and 13.7.
  The one clear exception is **alcohol**: only 24.7% of alcohol items are bought on days 0–1, which is 12.0 pp below
  all items. It is also bought less in the evening (−3.1 pp). Frozen (+1.7 pp) and babies (+1.6 pp) lean slightly
  to the evening.
- *Meaning:* one shared timing pattern is enough for staffing or promotions, with a separate pattern for alcohol.
  Weekday names are not given, because the mapping of 0–6 is not documented.

## Q2: What drives volume and reorders?
Source: `02_departments_products.sql`. 33,819,106 items in 3,346,083 orders; 49,685 products ordered.
Overall reorder rate: 0.590.

- **Produce (29.2% of items) and dairy eggs (16.7%) together make up 46% of all volume.**
  Snacks (8.9%) and beverages (8.3%) follow.
- **Dairy eggs has the highest reorder rate (0.670), then beverages (0.654) and produce (0.651).**
  Personal care (0.322) and pantry (0.347) are lowest: customers buy them rarely or keep switching.
- **Top aisles:** fresh fruits (11.2% of items) and fresh vegetables (10.6%). Among the top 10, milk has the
  highest reorder rate (0.782).
- **Top products:** Banana (491,291 items), Bag of Organic Bananas, Organic Strawberries, Organic Baby Spinach,
  Organic Hass Avocado. 9 of the top 10 are fresh fruit or vegetables.
- **The most loyal products are milk.** 8 of the top 10 by reorder rate are milk or cream products (0.841 to 0.861).
  Only products with at least 1,000 items were compared: 5,237 products.
- **Strong concentration:** 790 products (1.6%) make up half of all items. 4,559 products (9.2%) make up 80%.

## Q3: How large are baskets, and what comes first?
Source: `03_baskets.sql`. 3,346,083 orders with products.

- **Basket size:** average 10.1 items, median 8, 90th percentile 20, maximum 145. The average is above the median
  because a few very large baskets pull it up (a right-skewed distribution).
- **Size bands:** 31.1% of orders have 1–5 items and 31.1% have 6–10. Only 2.1% have more than 30.
- **Items added early are reordered more.** The reorder rate falls from 0.679 for the 1st item in the cart to 0.551
  for the 10th, and 0.501 for items in position 11 or later. Customers add their routine products first.
- **First in the cart:** Banana is first in 115,521 orders (23.5% of its orders). Spring Water has the highest first
  rate among the top 10 (30.1%).
- **Departments that go in first,** adjusted for basket size: alcohol (1.27), beverages (1.25) and dairy eggs (1.21).
  The ones that go in last are canned goods (0.70) and dry goods pasta (0.71).
- **Why the adjustment matters:** without it, alcohol's index is 2.29. In a basket of n items, each item is first
  with a chance of 1/n, so items from small baskets are "first" more often just by chance. Comparing with this
  chance-level expectation removes the basket-size effect. About four fifths of alcohol's raw lead (+1.29 above average, down to +0.27) was this effect.

## Q4: Which customer segments exist?
Source: `04_customer_segments.sql`. One row per customer (206,209), then two splits at the median.

- **How customers spread out** (median, with the 10th–90th percentile in brackets):
  - orders: 10 (4–38)
  - average days between orders: 15.0 (6.7–25.1)
  - average basket: 9.0 (3.5–17.7)
  - reorder rate without the first order: 0.50 (0.21–0.77)

| Segment | Customers | Share of customers | Share of orders | Avg orders | Avg days between orders | Reorder rate |
|---|---:|---:|---:|---:|---:|---:|
| Frequent routine | 68,881 | 33.4% | 61.7% | 30.6 | 9.3 | 0.682 |
| Frequent explorer | 35,300 | 17.1% | 12.7% | 12.3 | 10.6 | 0.343 |
| Occasional routine | 38,116 | 18.5% | 11.8% | 10.6 | 20.6 | 0.633 |
| Occasional explorer | 63,912 | 31.0% | 13.9% | 7.4 | 21.7 | 0.303 |

- **A third of the customers (Frequent routine) place 61.7% of all orders.** This is the core group to keep.
- **Occasional explorers (31%) order rarely and rarely repeat products.** They are the weakest-tied group.
- *Limits:* there is no recency, because there are no dates. Reorder rate rises with the number of orders (see Q6), so
  "routine" partly reflects a longer history. The median rules are simple and transparent; Chapter 8 can test
  data-driven clusters.

## Q5: Which products are bought together?
Source: `python/market_basket.py` (Chapter 8; run on the project server on 2026-12-10 with the same results as the test run). Full list: `reports/analysis/q5_product_pairs.csv` (created by the script, not in the repository); summary:
`reports/analysis/q5_market_basket.txt`. Chart: `reports/figures/q5_pairs_frequency_vs_lift.png`.

- **Scope:** the 5,237 products that are in at least 1,000 orders (82% of all items). Pairs had to be bought together
  in at least 1,000 orders: 12,394 pairs. Counts are exact. The denominator is all 3,346,083 orders with products.
- **Measures:** support = share of all orders with both products; confidence (A → B) = share of A's orders that also
  contain B; lift = how many times more often A and B are bought together than chance predicts (1 = chance).
- **The most frequent pairs are staple produce.** Bag of Organic Bananas + Organic Hass Avocado is the top pair
  (64,761 orders, 1.9% of all orders). Its lift is only 2.48: both products are simply in very many baskets.
- **The strongest associations are flavours of the same product line.** The highest lift is 757 (two Oh My Yog!
  yogurt flavours, 1,530 orders together). 48 of the 50 highest-lift pairs come from the same department, mostly
  dairy eggs (yogurts) and babies (baby food pouches). Customers buy several flavours of one product at once.
- **Confidence:** 65.9% of the orders with Oh My Yog! Organic Wild Quebec Blueberry also contain Oh My Yog! Pacific
  Coast Strawberry.
- **Substitutes show up as lift below 1.** Banana + Bag of Organic Bananas: lift 0.021 (1,204 orders together;
  chance would predict about 58,000). Strawberries + Organic Strawberries: 0.115. Customers choose one or the other.
- *Limits:* 97.2% of the kept pairs have lift above 1, but this is partly caused by the filter (pairs must be bought
  together in 1,000+ orders, which favours pairs that go together). Lift describes co-occurrence, not cause: it does
  not say that showing one product will sell the other. Rare products (fewer than 1,000 orders) are not covered.

## Q6: How does behaviour change over the lifecycle?
Source: `06_customer_lifecycle.sql`.

- **Survivorship bias shown.** If you compare all orders by order number (the naive view), the gap between orders
  falls from 15.3 days (order 2) to 4.1 days (orders 51–100). But only frequent shoppers ever reach order 50. For the
  **same** 11,464 customers who reach order 50, the gap only goes from 6.3 to 5.1 days. Most of the naive drop comes
  from *who* is in the group, not from customers changing.
- **The reorder rate really rises with experience.** For the same customers it goes 0.284 (order 2) → 0.666
  (order 10) → 0.819 (order 50). Customers settle into a routine.
- **Basket size stays about the same** (about 10 items; 11.0 at order 1 and 10.2 at order 50 for the same
  customers).
- **Relative timeline:** adding up the gaps gives the days from first to last order. The median is 151 days
  (25%–75%: 89–254). These are minimums, because gaps of "30 or more" count as 30.
- **Observation:** no customer's timeline is longer than 365 days, and 12,509 customers end at 355–365 days. The
  sample seems to cover at most about one year per customer. Instacart does not document this.

## What the analysis cannot say
- Nothing about revenue or price sensitivity (no prices).
- Nothing about seasons, trends or dates (no calendar dates).
- Nothing about one-time customers (the sample only has customers with 4+ orders).
- Associations only: for example, "routine products are added first" describes a pattern, not a cause.
