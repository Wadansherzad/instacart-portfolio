"""Database connection helpers for the Instacart portfolio (Chapter 8).

The password is never written in code. It is read from the file .env in the
project folder (the file is listed in .gitignore, so it never goes to GitHub):

    PGHOST=localhost
    PGPORT=5432
    PGDATABASE=instacart
    PGUSER=postgres
    PGPASSWORD=your-password-here

Variables that are already set in the environment win over .env.
"""
import io
import os
from pathlib import Path

import pandas as pd
import psycopg
from dotenv import load_dotenv
from psycopg.types.numeric import FloatLoader

PROJECT = Path(__file__).resolve().parent.parent   # the instacart-portfolio folder
load_dotenv(PROJECT / ".env")


def connect():
    """Open a connection to the instacart database with the settings from .env."""
    con = psycopg.connect(
        host=os.getenv("PGHOST", "localhost"),
        port=os.getenv("PGPORT", "5432"),
        dbname=os.getenv("PGDATABASE", "instacart"),
        user=os.getenv("PGUSER", "postgres"),
        password=os.getenv("PGPASSWORD"),
    )
    # NUMERIC values would arrive as Python Decimal objects, which cannot be mixed
    # with normal numbers in calculations and charts. Load them as float instead
    # (15-16 significant digits: more than enough for analysis results).
    con.adapters.register_loader("numeric", FloatLoader)
    return con


def query(sql, params=None):
    """Run a SELECT and return the result as a pandas DataFrame (for small results)."""
    with connect() as con, con.cursor() as cur:
        cur.execute(sql, params)
        columns = [c.name for c in cur.description]
        return pd.DataFrame(cur.fetchall(), columns=columns)


def copy_to_dataframe(sql, names, dtype):
    """Stream a large result with COPY into a DataFrame with a small data type.

    Not faster than query(), but much lighter: for 3 million rows, query() peaked
    at 575 MB of memory and this function at 76 MB (measured), because query()
    first creates one Python object per row.
    """
    buffer = io.BytesIO()
    with connect() as con, con.cursor() as cur:
        with cur.copy(f"COPY ({sql}) TO STDOUT") as copy:
            for chunk in copy:
                buffer.write(chunk)
    buffer.seek(0)
    return pd.read_csv(buffer, sep="\t", header=None, names=names, dtype=dtype)


if __name__ == "__main__":
    # Connection test:  python python/db.py
    print(query("SELECT current_database() AS database, current_user AS db_user, "
                "(SELECT count(*) FROM core.orders) AS orders"))
