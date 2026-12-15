/* =====================================================================
   05_analysis/run_all.sql  |  Chapter 7: run every analysis script
   ---------------------------------------------------------------------
   Writes the results of each script to its own text file in
   reports/analysis/ (\o sends query output to a file; \o alone sends it
   back to the screen). Takes about 2 to 3 minutes. Read-only.
   The screen only shows progress lines ("Q1 shopping times ...") and
   "Pager usage is off." for each script: that is normal.
   Run from the project folder (create the output folder first):
     New-Item -ItemType Directory -Force reports/analysis
     psql -U postgres -h localhost -d instacart -f sql/05_analysis/run_all.sql
   Business question 5 (products bought together: support, confidence,
   lift) is answered in Chapter 8 with Python.
   ===================================================================== */

\set ON_ERROR_STOP on
\echo 'Q1 shopping times ...'
\o reports/analysis/q1_shopping_times.txt
\ir 01_shopping_times.sql
\o
\echo 'Q2 departments and products ...'
\o reports/analysis/q2_departments_products.txt
\ir 02_departments_products.sql
\o
\echo 'Q3 baskets ...'
\o reports/analysis/q3_baskets.txt
\ir 03_baskets.sql
\o
\echo 'Q4 customer segments ...'
\o reports/analysis/q4_customer_segments.txt
\ir 04_customer_segments.sql
\o
\echo 'Q6 customer lifecycle ...'
\o reports/analysis/q6_customer_lifecycle.txt
\ir 06_customer_lifecycle.sql
\o
\echo 'Done: results are in reports/analysis/'
