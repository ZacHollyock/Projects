from datetime import datetime
from pathlib import Path

import duckdb
import pandas as pd

HERE = Path(__file__).parent
RAW = HERE / "raw_files"
DATABASE = HERE / "mine.duckdb"

SOURCES = {
    "production": "production_loads_messy.xlsx",
    "maintenance": "maintenance_downtime_messy.xlsx",
    "hse": "hse_leading_indicators_messy.xlsx",
}


def find_header_row(path, sheet_name):
    """Return the row number of the header: the first row that is mostly filled in."""
    preview = pd.read_excel(path, sheet_name=sheet_name, header=None, nrows=20)
    filled = preview.notna().sum(axis=1)
    threshold = filled.max() * 0.8
    return filled[filled >= threshold].index[0]


def read_all_sheets(path, loaded_at):
    """Read every sheet in a file, label each row with its source, and stack them into one table."""
    tables = []
    for sheet_name in pd.ExcelFile(path).sheet_names:
        header_row = find_header_row(path, sheet_name)
        df = pd.read_excel(path, sheet_name=sheet_name, skiprows=header_row, dtype=str)
        df = df.dropna(how="all")
        df["source_file"] = path.name
        df["source_sheet"] = sheet_name
        df["loaded_at"] = loaded_at
        df = df.dropna(how="all")
        df["source_row"] = df.index + header_row + 2   # the row number you'd see in Excel
        df["source_file"] = path.name
        tables.append(df)
    return pd.concat(tables, ignore_index=True)


loaded_at = datetime.now()
con = duckdb.connect(str(DATABASE))

for name, file_name in SOURCES.items():
    df = read_all_sheets(RAW / file_name, loaded_at)

    table = f"raw_{name}"
    con.register("incoming", df)
    con.execute(f"CREATE OR REPLACE TABLE {table} AS SELECT * FROM incoming")
    con.unregister("incoming")

    rows = con.execute(f"SELECT COUNT(*) FROM {table}").fetchall()[0][0]
    print(f"{table:16} | {rows:7,} rows | {len(df.columns)} columns")

con.close()
print(f"\nSaved to {DATABASE.name}")
