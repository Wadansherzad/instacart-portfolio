"""Charts for the findings of Chapters 7 and 8 (saved to reports/figures/).

Every chart reads small, aggregated results from PostgreSQL (the heavy work stays
in the database). Question 5 reads reports/analysis/q5_product_pairs.csv, so run
market_basket.py first.
Run from the project folder:  python python/make_charts.py   (about 1 minute)
"""
import textwrap

import matplotlib
matplotlib.use("Agg")                       # draw to files, no window needed
import matplotlib.pyplot as plt
import numpy as np
import pandas as pd
from matplotlib.ticker import FuncFormatter, PercentFormatter

from db import PROJECT, query

FIG_DIR = PROJECT / "reports" / "figures"
FIG_DIR.mkdir(parents=True, exist_ok=True)

# Colours: one blue for single series; blue + orange when two series are compared.
BLUE, ORANGE = "#257de0", "#f47230"
TEXT, TEXT_2, GRID = "#191919", "#666666", "#e6e6e6"
plt.rcParams.update({
    "font.family": "DejaVu Sans", "font.size": 10, "text.color": TEXT,
    "axes.labelcolor": TEXT_2, "axes.edgecolor": "#bdbdbd", "axes.titlesize": 12,
    "axes.titleweight": "bold", "axes.titlelocation": "left", "axes.grid": True,
    "grid.color": GRID, "grid.linewidth": 0.8, "axes.axisbelow": True,
    "xtick.color": TEXT_2, "ytick.color": TEXT_2,
    "axes.spines.top": False, "axes.spines.right": False,
})
thousands = FuncFormatter(lambda v, _: f"{v:,.0f}")


def note(fig, text):
    """Caveat line below the plot, so it travels with the image (bbox_inches="tight"
    in save() makes room for it)."""
    fig.text(0.01, -0.02, text, fontsize=8, color=TEXT_2, ha="left", va="top")


def save(fig, name):
    fig.savefig(FIG_DIR / name, dpi=150, bbox_inches="tight", facecolor="white")
    plt.close(fig)
    print("saved", name)


# Q1 ------------------------------------------------------------------------------
df = query("""SELECT order_dow, order_hour_of_day AS hour, count(*) AS orders
              FROM core.orders GROUP BY 1, 2""")
grid = df.pivot(index="order_dow", columns="hour", values="orders").sort_index()
fig, ax = plt.subplots(figsize=(10, 3.6))
img = ax.imshow(grid.values / 1000, cmap="Blues", aspect="auto")
ax.set_xticks(range(24), [str(h) for h in range(24)])
ax.set_yticks(range(7), [f"day {d}" for d in grid.index])
ax.set_xlabel("Hour of day")
ax.grid(False)
cbar = fig.colorbar(img, ax=ax, pad=0.01)
cbar.set_label("Orders (thousands)", color=TEXT_2)
ax.set_title("Orders by day of week and hour (all 3,421,083 orders)")
note(fig, "Day numbers 0-6 as in the data: the mapping to weekday names is not documented.")
save(fig, "q1_orders_day_hour_heatmap.png")

# Q2 ------------------------------------------------------------------------------
df = query("""WITH pp AS (SELECT product_id, count(*) AS items, sum(reordered) AS reorders
                          FROM core.order_products GROUP BY product_id)
              SELECT d.department, sum(items) AS items, sum(reorders) AS reorders,
                     sum(reorders)::float / sum(items) AS reorder_rate
              FROM pp JOIN core.products p USING (product_id)
                      JOIN core.departments d USING (department_id)
              GROUP BY d.department""")
df["share"] = df["items"] / df["items"].sum()
overall_rate = df["reorders"].sum() / df["items"].sum()     # 0.590 for all items
df = df.sort_values("share")
fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(10, 6.5), sharey=True)
ax1.barh(df["department"], df["share"], color=BLUE, height=0.7)
ax1.xaxis.set_major_formatter(PercentFormatter(1, decimals=0))
ax1.set_title("Share of all items")
for y, v in enumerate(df["share"]):
    ax1.text(v + 0.004, y, f"{v:.1%}", va="center", fontsize=8, color=TEXT)
ax2.barh(df["department"], df["reorder_rate"], color=BLUE, height=0.7)
ax2.axvline(overall_rate, color=TEXT_2, linewidth=1, linestyle="--")
ax2.text(overall_rate + 0.005, -0.9, f"all items {overall_rate:.3f}", fontsize=8, color=TEXT_2)
ax2.set_xlim(0, 0.8)
ax2.set_title("Reorder rate")
for ax in (ax1, ax2):
    ax.grid(axis="y", visible=False)
fig.suptitle("Departments: volume and reorder rate (33,819,106 items)", x=0.01, ha="left",
             fontweight="bold", fontsize=12)
note(fig, "Item = one product in one order (no quantities or prices in the data). "
          "Reorder rate = share of items bought before by the same customer.")
fig.tight_layout(rect=(0, 0.03, 1, 0.97))
save(fig, "q2_departments_share_reorder.png")

# Q3 ------------------------------------------------------------------------------
df = query("""SELECT least(n, 50) AS basket_size, count(*) AS orders
              FROM (SELECT order_id, count(*) AS n FROM core.order_products
                    GROUP BY order_id) AS b
              GROUP BY 1 ORDER BY 1""")
fig, ax = plt.subplots(figsize=(10, 4))
ax.bar(df["basket_size"], df["orders"], color=BLUE, width=0.8)
ax.yaxis.set_major_formatter(thousands)
ax.set_xlabel("Items in the order (50 = 50 or more)")
ax.set_ylabel("Orders")
ax.grid(axis="x", visible=False)
for x, label in ((8, "median 8"), (10.11, "average 10.1")):
    ax.axvline(x, color=TEXT, linewidth=1, linestyle="--")
    ax.text(x + 0.4, ax.get_ylim()[1] * (0.92 if x == 8 else 0.82), label, fontsize=9)
ax.set_title("Basket size: orders by number of items (3,346,083 orders)")
save(fig, "q3_basket_size.png")

df = query("""SELECT least(add_to_cart_order, 20) AS position, avg(reordered) AS reorder_rate
              FROM core.order_products GROUP BY 1 ORDER BY 1""")
fig, ax = plt.subplots(figsize=(10, 3.8))
ax.plot(df["position"], df["reorder_rate"], color=BLUE, linewidth=2, marker="o", markersize=5)
ax.set_xticks(range(1, 21), [str(p) for p in range(1, 20)] + ["20+"])
ax.set_ylim(0.4, 0.72)
ax.set_xlabel("Position in the cart")
ax.set_ylabel("Reorder rate")
for i in (0, len(df) - 1):
    ax.annotate(f"{df['reorder_rate'][i]:.3f}", (df["position"][i], df["reorder_rate"][i]),
                textcoords="offset points", xytext=(0, 8), ha="center", fontsize=9)
ax.set_title("Items added earlier are reordered more")
save(fig, "q3_reorder_by_cart_position.png")

# Q4 ------------------------------------------------------------------------------
df = query("""WITH per_order AS (SELECT order_id, count(*) AS items, sum(reordered) AS reorders
                                 FROM core.order_products GROUP BY order_id),
              customer AS (
                SELECT o.user_id, count(*) AS orders,
                       avg(o.days_since_prior_order) AS avg_gap,
                       sum(po.reorders) FILTER (WHERE o.order_number > 1)::numeric
                         / sum(po.items) FILTER (WHERE o.order_number > 1) AS reorder_rate
                FROM core.orders o LEFT JOIN per_order po ON po.order_id = o.order_id
                GROUP BY o.user_id)
              SELECT CASE WHEN avg_gap <= 15 THEN 'Frequent' ELSE 'Occasional' END || ' ' ||
                     CASE WHEN reorder_rate >= 0.5 THEN 'routine' ELSE 'explorer' END AS segment,
                     count(*)::float / sum(count(*)) OVER () AS pct_customers,
                     sum(orders)::float / sum(sum(orders)) OVER () AS pct_orders
              FROM customer GROUP BY 1 ORDER BY 1""")
x = np.arange(len(df))
fig, ax = plt.subplots(figsize=(10, 4.2))
for offset, col, colour, label in ((-0.2, "pct_customers", BLUE, "Share of customers"),
                                   (0.2, "pct_orders", ORANGE, "Share of orders")):
    bars = ax.bar(x + offset, df[col], width=0.38, color=colour, label=label)
    ax.bar_label(bars, labels=[f"{v:.1%}" for v in df[col]], fontsize=9, padding=2)
ax.set_xticks(x, df["segment"])
ax.yaxis.set_major_formatter(PercentFormatter(1, decimals=0))
ax.grid(axis="x", visible=False)
ax.legend(frameon=False, loc="upper left")
ax.set_title("Customer segments: share of customers and share of orders (206,209 customers)")
note(fig, "Frequent = 15 days or less between orders on average; routine = reorder rate 0.50 or more "
          "(first order left out). Customers with 4-100 orders only.")
save(fig, "q4_customer_segments.png")

# Q5 ------------------------------------------------------------------------------
pairs = pd.read_csv(PROJECT / "reports" / "analysis" / "q5_product_pairs.csv")
fig, ax = plt.subplots(figsize=(10, 5))
ax.scatter(pairs["orders_ab"], pairs["lift"], s=8, color=BLUE, alpha=0.35, linewidths=0)
ax.set_xscale("log")
ax.set_yscale("log")
ax.axhline(1, color=TEXT_2, linewidth=1, linestyle="--")
ax.text(pairs["orders_ab"].max(), 1.08, "lift 1 = chance", fontsize=8, color=TEXT_2, ha="right")
ax.xaxis.set_major_formatter(thousands)
ax.yaxis.set_major_formatter(FuncFormatter(lambda v, _: f"{v:g}"))
ax.set_xlabel("Orders containing both products (log scale)")
ax.set_ylabel("Lift (log scale)")
labelled = [(pairs.nlargest(1, "lift"), (12, -6), "left"),        # highest lift
            (pairs.nlargest(1, "orders_ab"), (-8, 14), "right"),  # most frequent pair
            (pairs.nsmallest(1, "lift"), (12, 0), "left")]        # lowest lift
for row, offset, align in labelled:
    r = row.iloc[0]
    label = (textwrap.shorten(r["name_a"], 42, placeholder="...") + " +\n"
             + textwrap.shorten(r["name_b"], 42, placeholder="...") + f"  (lift {r['lift']:.3g})")
    ax.annotate(label, (r["orders_ab"], r["lift"]), textcoords="offset points",
                xytext=offset, ha=align, va="center", fontsize=8,
                arrowprops=dict(arrowstyle="-", color=TEXT_2, linewidth=0.8))
ax.set_title(f"Product pairs: frequency vs lift ({len(pairs):,} pairs bought together "
             "in 1,000+ orders)")
note(fig, "Lift = how many times more often two products are bought together than chance "
          "predicts. Products in 1,000+ orders only.")
save(fig, "q5_pairs_frequency_vs_lift.png")

# Q6 ------------------------------------------------------------------------------
df = query("""WITH cohort AS (SELECT user_id FROM core.orders GROUP BY user_id
                              HAVING max(order_number) >= 50)
              SELECT o.order_number,
                     avg(o.days_since_prior_order) AS all_customers,
                     avg(o.days_since_prior_order) FILTER (WHERE c.user_id IS NOT NULL)
                       AS same_customers
              FROM core.orders o LEFT JOIN cohort c ON c.user_id = o.user_id
              WHERE o.order_number BETWEEN 2 AND 50
              GROUP BY o.order_number ORDER BY o.order_number""")
fig, ax = plt.subplots(figsize=(10, 4.2))
for col, colour, label in (("all_customers", BLUE, "All customers (naive)"),
                           ("same_customers", ORANGE, "Same 11,464 customers with 50+ orders")):
    ax.plot(df["order_number"], df[col], color=colour, linewidth=2)
    # direct label near order 12, where the two lines are far apart
    y = df.loc[df["order_number"] == 12, col].iloc[0]
    ax.text(12.5, y + (0.8 if col == "all_customers" else -0.8), label, fontsize=9,
            color=TEXT, va="bottom" if col == "all_customers" else "top")
ax.set_xlim(1, 50)
ax.set_ylim(0, 17)
ax.set_xlabel("Order number")
ax.set_ylabel("Average days since previous order")
ax.set_title("Days between orders: all customers vs a fixed group (survivorship bias)")
note(fig, "Days are capped at 30 in the data (30 = 30 or more). Order 1 has no previous order.")
save(fig, "q6_gap_survivorship.png")
