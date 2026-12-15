# Instacart Market Basket Analysis

How do 206,209 online grocery customers shop, what do they reorder, and which products end up in the same basket?
This project takes 33.8 million order items from raw CSV files to a 10-page Power BI report, using
**PostgreSQL, Python and Power BI**.

![Overview page of the Power BI report](reports/powerbi/page_01_overview.png)

## Key findings

| Question | Answer |
|---|---|
| **When do customers shop?** | 64.9% of orders are placed between 09:00 and 16:59. Two of the seven days are clearly busier (17.6% and 17.2% of orders). |
| **What do they buy?** | Produce (29.2%) and dairy & eggs (16.7%) make up 46% of all items. Only 790 products (1.6%) account for half of the volume. |
| **What do they reorder?** | 59.0% of all items are reorders. Milk is the most routine aisle (78.2%). |
| **How large is a basket?** | The median is 8 items. Routine products go in first: the reorder rate falls from 67.9% for the 1st item to 50.1% from the 11th item on. |
| **Who are the customers?** | One third of them ("Frequent routine") place 61.7% of all orders. |
| **What is bought together?** | The most frequent pair is Bag of Organic Bananas + Organic Hass Avocado (64,761 orders). The strongest links are between flavours of similar products, mostly yogurt and baby food. |
| **How does behaviour change?** | Customers who reach 50 orders go from a 28.4% reorder rate in order 2 to 81.9% in order 50. Their basket size stays at about 10 items. |

### What a grocery shop could test
- **Protect the routine.** Offer frequent customers a list of their usual products at the start of an order, and compare
  their orders with a group that does not see the list.
- **Watch the stock of routine products.** Milk, fresh fruit and eggs are in the aisles that customers reorder most.
- **Suggest flavours, not only bestsellers.** Frequent pairs are often just popular products. Lift shows the real links.

These are ideas to test. The data shows patterns, not causes.

Full results: [docs/ANALYSIS_FINDINGS.md](docs/ANALYSIS_FINDINGS.md)

## The Power BI report

| Shopping times | Departments and aisles |
|---|---|
| ![Shopping times](reports/powerbi/page_02_shopping_times.png) | ![Departments and aisles](reports/powerbi/page_03_departments_aisles.png) |
| **Reorder and loyalty** | **Customer segments** |
| ![Reorder and loyalty](reports/powerbi/page_05_reorder_loyalty.png) | ![Customer segments](reports/powerbi/page_06_customer_segments.png) |
| **Basket composition** | **Product affinity** |
| ![Basket composition](reports/powerbi/page_07_basket_composition.png) | ![Product affinity](reports/powerbi/page_08_product_affinity.png) |
| **Customer lifecycle** | **Data notes** |
| ![Customer lifecycle](reports/powerbi/page_09_customer_lifecycle.png) | ![Data notes](reports/powerbi/page_10_data_notes.png) |

Page 4 is a drill-through page. It shows the details of one selected product, here Banana:

![Product deep-dive for Banana](reports/powerbi/page_04_product_deep_dive.png)

The report file (.pbix) is not in this repository, because it contains data derived from the Kaggle dataset. The model,
all DAX measures and the page layouts are described in [docs/POWERBI_MODEL.md](docs/POWERBI_MODEL.md).

## How it works

```mermaid
flowchart LR
    A[6 CSV files] --> B[(PostgreSQL<br/>typed tables, keys)]
    B --> C[Quality checks<br/>and SQL analysis]
    B --> D[Python<br/>product pairs]
    B --> E[12 reporting views]
    D --> E
    E --> F[Power BI<br/>star schema, DAX]
```

Some decisions that shaped the result:

- **Data quality first.** 14 checks run after loading: 13 pass and 1 gives a warning. 100 product names repeat another
  name when capital letters are ignored. The products concerned make up 0.56% of all items.
  [Details](docs/DATA_QUALITY_FINDINGS.md)
- **One measured index.** A two-column index cut a product query from 1,090 ms to 2.6 ms. The one-column version was
  smaller, but slower in the tests. [Details](docs/PERFORMANCE_LOG.md)
- **Comparing the same people.** Days between orders seem to fall from 15.3 to 4.1 as customers place more orders. For the
  11,464 customers who reach order 50, they only fall from 6.3 to 5.1. Most of the drop is survivorship bias.
- **Comparing with chance.** Alcohol looks 2.29 times as likely as average to be first in the cart. After correcting for
  its small baskets, the factor is 1.27.
- **Small data for Power BI.** The report imports 12 aggregated views instead of 33.8 million rows.
  [Model and DAX](docs/POWERBI_MODEL.md)

## Limits of the data

- **No prices:** the report shows volume and behaviour, not revenue or profit.
- **No calendar dates:** there are no trends or seasons. The dataset does not document which weekday each day number is.
- **75,000 orders have no product list** (the hidden test set of the Kaggle competition). They are used for shopping
  times only.
- **Days between orders stop at 30,** so 30 means "30 or more".
- **Every customer has 4 to 100 orders:** one-time customers are not in the data.

## Run it yourself

You need PostgreSQL (built with version 19), Python 3 and Power BI Desktop (Windows). Run the commands in PowerShell from
the project folder.

1. Download the data from Kaggle and extract the six CSV files into `data/raw/`. See [data/README.md](data/README.md).
2. Create the database, load the data and check it:
   ```powershell
   psql -U postgres -h localhost -c "CREATE DATABASE instacart ENCODING 'UTF8' TEMPLATE template0;"
   psql -U postgres -h localhost -d instacart -f sql/01_schema.sql
   psql -U postgres -h localhost -d instacart -f sql/02_load.sql
   psql -U postgres -h localhost -d instacart -f sql/03_quality_checks.sql
   psql -U postgres -h localhost -d instacart -f sql/04_indexes.sql
   psql -U postgres -h localhost -d instacart -f sql/05_analysis/run_all.sql
   ```
   `01_schema.sql` deletes and rebuilds the schema `core`, so use a separate database.
3. Copy `.env.example` to `.env`, enter your own password, and run the Python part:
   ```powershell
   Copy-Item .env.example .env
   python -m pip install -r python/requirements.txt
   python python/market_basket.py
   python python/make_charts.py
   ```
   `market_basket.py` also writes `reports/analysis/q5_product_pairs.csv`, which step 4 needs.
4. Build the reporting views. Then connect Power BI to the schema `reporting`, as described in
   [docs/POWERBI_MODEL.md](docs/POWERBI_MODEL.md):
   ```powershell
   psql -U postgres -h localhost -d instacart -f sql/06_powerbi_views.sql
   ```

## Project structure

| Folder | Content |
|---|---|
| `sql/` | Schema, loading, quality checks, index, analysis and reporting views, numbered in the order of use |
| `python/` | Market basket analysis and charts |
| `reports/` | Query results, charts and report screenshots |
| `docs/` | Findings, data quality, performance and the Power BI model |
| `data/` | Download instructions only; the data itself is not in this repository |

## How I worked with AI

I used Claude as a development and learning assistant. It drafted most of the SQL, Python and documentation. I ran every
step on my own PostgreSQL server and built the 10-page Power BI report. Together, we compared the report with values
calculated in SQL.

AI makes the work faster, but every result still needs a check. I solved two problems with Claude's help:

- **The first data load failed.** I ran the script on my server and it stopped with an error in the product file. The
  cause was a different text encoding on my computer. After the fix, I ran the load again and checked that all six tables
  had the expected number of rows.
- **A chart showed the same value everywhere.** Every position in the cart had a reorder rate of 59.0%. I traced this to
  the measure in the chart: it read the product table, which the filter for the cart position does not reach. I replaced
  it with a measure on the cart table. The line now falls from 67.9% to 50.1%, as in the SQL results.

Before data analytics, I worked for more than 10 years in monitoring, evaluation and grant management. Checking the
evidence before reporting a result was part of that work, and I use the same habit with AI.

## Data source

"The Instacart Online Grocery Shopping Dataset 2017", from the Kaggle competition
[Instacart Market Basket Analysis](https://www.kaggle.com/c/instacart-market-basket-analysis). The raw data, the
Power BI file and the full list of product pairs are not included here.

## Author

Wadan Sherzad | [LinkedIn](https://www.linkedin.com/in/wadan-sherzad-5ab71a2a/)
