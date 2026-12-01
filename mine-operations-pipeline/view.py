from pathlib import Path

import duckdb

DATABASE = Path(__file__).parent / "mine.duckdb"

con = duckdb.connect(str(DATABASE))
con.sql("INSTALL ui; LOAD ui; CALL start_ui();")
input("Viewer open in your browser. Press Enter here to close it...")
con.close()