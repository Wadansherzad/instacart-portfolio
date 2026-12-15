"""Business question 5: which products are bought together? (Chapter 8)

For every pair of products A and B:
    support    = orders with A and B / all orders
    confidence = orders with A and B / orders with A    (A -> B; and B -> A)
    lift       = support(A,B) / (support(A) * support(B))
                 1 = bought together as often as chance predicts, 2 = twice as often.

Method: one row per order and one column per product, 1 = in the order (a sparse
matrix, because almost all cells are 0). Multiplying the matrix by itself (X.T @ X)
counts, for every pair of products, the orders that contain both.

Scope: products in at least MIN_PRODUCT_ORDERS orders (5,237 products, 82% of all
items). Counts for these products are exact. Pairs must occur in at least
MIN_PAIR_ORDERS orders, so that the rates rest on enough data.

Output: reports/analysis/q5_product_pairs.csv (all pairs kept)
        reports/analysis/q5_market_basket.txt (summary and top lists)
Run from the project folder:  python python/market_basket.py   (about 1 minute)
"""
import time

import numpy as np
import pandas as pd
import scipy.sparse as sp

from db import PROJECT, copy_to_dataframe, query

MIN_PRODUCT_ORDERS = 1000
MIN_PAIR_ORDERS = 1000
OUT_DIR = PROJECT / "reports" / "analysis"

start = time.time()

# 1. Denominator: ALL orders that have products (prior + train), not only orders
#    with frequent products. Support is a share of all baskets.
n_orders = int(query("SELECT count(*) AS n FROM (SELECT order_id FROM core.order_products "
                     "GROUP BY order_id) AS o")["n"][0])

# 2. Order-product rows of the frequent products only (about 27.8 million rows).
rows = copy_to_dataframe(
    f"""SELECT op.order_id, op.product_id
        FROM   core.order_products op
        JOIN  (SELECT product_id FROM core.order_products
               GROUP BY product_id HAVING count(*) >= {MIN_PRODUCT_ORDERS}) AS f
               ON f.product_id = op.product_id""",
    names=["order_id", "product_id"], dtype="int32")
print(f"loaded {len(rows):,} rows in {time.time() - start:.0f} s")

# 3. Sparse order x product matrix. factorize() turns ids into 0, 1, 2 ... positions.
order_pos, _ = pd.factorize(rows["order_id"])
product_pos, product_ids = pd.factorize(rows["product_id"])
X = sp.csr_matrix((np.ones(len(rows), dtype=np.int32), (order_pos, product_pos)),
                  shape=(order_pos.max() + 1, len(product_ids)))
del rows

# 4. Co-occurrence counts: cell (i, j) = orders with product i AND product j.
#    The diagonal (i, i) = orders with product i.
co = (X.T @ X).tocoo()
product_orders = np.asarray(X.sum(axis=0)).ravel().astype(np.int64)
upper = (co.row < co.col) & (co.data >= MIN_PAIR_ORDERS)   # each pair once
a, b = co.row[upper], co.col[upper]
n_ab = co.data[upper].astype(np.int64)
# int64, not int32: orders_ab * n_orders reaches about 10 billion, far above the
# int32 limit of 2.1 billion. With int32 the numbers wrap around (the test run
# showed negative lifts).

pairs = pd.DataFrame({
    "product_a": product_ids[a],
    "product_b": product_ids[b],
    "orders_a": product_orders[a],
    "orders_b": product_orders[b],
    "orders_ab": n_ab,
})
pairs["support"] = pairs["orders_ab"] / n_orders
pairs["confidence_a_to_b"] = pairs["orders_ab"] / pairs["orders_a"]
pairs["confidence_b_to_a"] = pairs["orders_ab"] / pairs["orders_b"]
pairs["lift"] = (pairs["orders_ab"] / n_orders) / (
    (pairs["orders_a"] / n_orders) * (pairs["orders_b"] / n_orders))
assert (pairs["lift"] > 0).all() and (pairs["confidence_a_to_b"] <= 1).all()

# 5. Add names and departments (small lookup query).
names = query("""SELECT p.product_id, p.product_name, d.department
                 FROM core.products p JOIN core.departments d USING (department_id)""")
for side in ("a", "b"):
    pairs = pairs.merge(names.rename(columns={
        "product_id": f"product_{side}", "product_name": f"name_{side}",
        "department": f"department_{side}"}), on=f"product_{side}")
pairs = pairs.sort_values("lift", ascending=False).reset_index(drop=True)

OUT_DIR.mkdir(parents=True, exist_ok=True)
pairs.round({"support": 6, "confidence_a_to_b": 4, "confidence_b_to_a": 4, "lift": 3}).to_csv(
    OUT_DIR / "q5_product_pairs.csv", index=False)


# 6. Summary for the findings log.
def top(df, by, cols, n=10):
    return df.nlargest(n, by)[cols].round(
        {"support": 4, "confidence": 3, "lift": 2}).to_string(index=False)


# A rule has a direction: "if A is in the basket, then B" (A -> B). Each pair gives
# two rules, so both directions are listed before ranking by confidence.
rules = pd.concat([
    pairs.rename(columns={"name_a": "if_bought", "name_b": "then_bought",
                          "confidence_a_to_b": "confidence"}),
    pairs.rename(columns={"name_b": "if_bought", "name_a": "then_bought",
                          "confidence_b_to_a": "confidence"}),
])
pair_cols = ["name_a", "name_b", "orders_ab", "support", "lift"]
rule_cols = ["if_bought", "then_bought", "orders_ab", "confidence", "lift"]


same_dept = (pairs["department_a"] == pairs["department_b"]).mean()
summary = [
    f"Orders with products (denominator): {n_orders:,}",
    f"Products analysed (>= {MIN_PRODUCT_ORDERS:,} orders): {len(product_ids):,}",
    f"Pairs bought together in >= {MIN_PAIR_ORDERS:,} orders: {len(pairs):,}",
    f"Pairs with lift > 1: {(pairs['lift'] > 1).mean():.1%}   lift > 2: {(pairs['lift'] > 2).sum():,}"
    f"   lift < 1: {(pairs['lift'] < 1).sum():,}",
    f"Pairs from the same department: {same_dept:.1%}",
    "", "Top 10 pairs by number of orders together:", top(pairs, "orders_ab", pair_cols),
    "", "Top 10 pairs by lift:", top(pairs, "lift", pair_cols),
    "", "Top 10 rules by confidence (if A then B):", top(rules, "confidence", rule_cols),
    "", "Lowest 5 pairs by lift (bought together LESS often than chance):",
    pairs.nsmallest(5, "lift")[pair_cols].round({"support": 4, "lift": 3}).to_string(index=False),
]
(OUT_DIR / "q5_market_basket.txt").write_text("\n".join(summary) + "\n", encoding="utf-8")
print("\n".join(summary))
print(f"\ndone in {time.time() - start:.0f} s: reports/analysis/q5_product_pairs.csv")
