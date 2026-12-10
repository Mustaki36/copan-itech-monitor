"""Read the actual browser-downloaded workbook using an independent XLSX reader."""
import sys
from openpyxl import load_workbook

sheet = load_workbook(sys.argv[1], read_only=True)["Traslados PR"]
rows = list(sheet.values)
assert "Tipo de PR actual" in rows[4]
type_column = rows[4].index("Tipo de PR actual")
entries = [row for row in rows[5:] if row[0] == "PR-302"]
assert len(entries) == 1
record = entries[0]
assert record[1] and record[2:4] == ("131", "132")
assert record[type_column] == "Transporte QA"
print("PASS XLSX contains non-printer transfer, permanent identity, both RIS and type")
