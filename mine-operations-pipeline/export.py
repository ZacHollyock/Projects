from pathlib import Path

import duckdb

HERE = Path(__file__).parent
DATABASE = HERE / "mine.duckdb"
OUT = HERE / "powerbi_data"

# the gold layer: the only tables Power BI should see
TABLES = [
    "dim_date",
    "dim_equipment",
    "dim_people",
    "fct_loads",
    "fct_downtime",
    "fct_hse_daily",
]

OUT.mkdir(exist_ok=True)
con = duckdb.connect(str(DATABASE), read_only=True)

for table in TABLES:
    path = OUT / f"{table}.parquet"
    con.execute(f"COPY {table} TO '{path.as_posix()}' (FORMAT parquet)")
    rows = con.execute(f"SELECT COUNT(*) FROM {table}").fetchall()[0][0]
    print(f"{table:15} | {rows:7,} rows -> {path.name}")

con.close()
print(f"\nExported to {OUT.name}/")