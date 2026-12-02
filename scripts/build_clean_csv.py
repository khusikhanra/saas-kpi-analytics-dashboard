"""Rebuild data/Cleaned_SaaS_Metrics.csv from the Excel financial model.

Usage (from the repository root):
    python scripts/build_clean_csv.py

Reads three sheets of `data/SaaS Model vCurrent.xlsx`, un-pivots each from a
wide layout (one column per month) to a long layout, and writes a tidy CSV with
the columns Date (ISO-8601), Sheet_Source, Metric, Value.

Notes
-----
* Values are written at full precision; the committed CSV agrees to within 0.005.
* Some metric labels legitimately repeat inside a sheet (for example
  "(+) New Subscribers" appears once for the monthly-plan block and once for the
  annual-plan block). Only rows that are identical in all four columns are
  dropped; repeated labels are kept on purpose and must be summed downstream.
"""
from pathlib import Path

import pandas as pd

ROOT = Path(__file__).resolve().parent.parent
XLSX = ROOT / "data" / "SaaS Model vCurrent.xlsx"
OUT = ROOT / "data" / "Cleaned_SaaS_Metrics.csv"
SHEETS = ["Subscribers & Revenue", "Detailed Metrics", "Summary Financials"]

DATE_ROW = 5        # zero-based row holding the month-start dates
FIRST_VALUE_COL = 6 # zero-based column of the first month
FIRST_METRIC_ROW = 8
METRIC_COL = 2      # zero-based column holding the metric label


def parse_sheet(sheet: str) -> pd.DataFrame:
    raw = pd.read_excel(XLSX, sheet_name=sheet, header=None)

    date_cols, dates = [], []
    for col, val in raw.iloc[DATE_ROW, FIRST_VALUE_COL:].items():
        if pd.notna(val):
            ts = pd.to_datetime(val, errors="coerce")
            if pd.notna(ts):
                date_cols.append(col)
                dates.append(ts)

    rows = []
    for r in range(FIRST_METRIC_ROW, len(raw)):
        label = raw.iloc[r, METRIC_COL]
        if pd.isna(label) or not str(label).strip():
            continue
        for ts, val in zip(dates, raw.iloc[r, date_cols].values):
            num = pd.to_numeric(val, errors="coerce")
            if pd.notna(num):
                rows.append({"Date": ts, "Sheet_Source": sheet,
                             "Metric": str(label).strip(), "Value": num})
    return pd.DataFrame(rows)


def main() -> None:
    df = pd.concat([parse_sheet(s) for s in SHEETS], ignore_index=True).drop_duplicates()
    df["Date"] = df["Date"].dt.strftime("%Y-%m-%d")
    df.to_csv(OUT, index=False)
    print(f"Wrote {len(df):,} rows, {df['Metric'].nunique()} metrics, "
          f"{df['Date'].nunique()} months -> {OUT.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
