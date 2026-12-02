<img width="2800" height="680" alt="00_hero_banner" src="https://github.com/user-attachments/assets/57e3fb8c-e9b5-45d3-acc6-bf92633d730b" />

<div align="center">

![Excel](https://img.shields.io/badge/Excel-Financial%20Model-217346?style=flat-square&logo=microsoft-excel&logoColor=white)
![Python](https://img.shields.io/badge/Python-pandas%20ETL-3776AB?style=flat-square&logo=python&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-KPI%20Views-4169E1?style=flat-square&logo=postgresql&logoColor=white)
![Power BI](https://img.shields.io/badge/Power%20BI-Executive%20Report-F2C811?style=flat-square&logo=powerbi&logoColor=black)
![Streamlit](https://img.shields.io/badge/Streamlit-Companion%20App-FF4B4B?style=flat-square&logo=streamlit&logoColor=white)
![Data](https://img.shields.io/badge/data-synthetic-9CA3AF?style=flat-square)
![License](https://img.shields.io/badge/license-MIT-9CA3AF?style=flat-square)

**An analytics-engineering pipeline for a simulated SaaS company: a hand-built Excel financial model, reshaped by Python into a tidy fact table, served through tested PostgreSQL views, and reported in a 5-page Power BI dashboard, plus an honest audit of where that dashboard goes wrong.**

</div>

---

## At a glance

| | |
|---|---|
| **Scenario** | 5-year (Jan 2024 to Dec 2028) SaaS model with a monthly plan ($30/mo) and an annual plan ($330/yr). All data is synthetic. |
| **Data** | 7,315 rows, 102 metrics, 60 months, from 3 sheets of an 8-sheet Excel model |
| **SQL** | 1 fact table, 6 views, 1 table function, 1 audit table with triggers. Idempotent script with a built-in self-check (PostgreSQL 16) |
| **Report** | 5 pages, 111 visuals, 88 DAX measures, 6 PostgreSQL objects plus 6 hand-defined support tables |
| **Extras** | Streamlit app on the clean CSV, a script that rebuilds the CSV from Excel, a documented [model audit](#audit-of-the-shipped-power-bi-report-v1) |

### What the model says (month 60, Dec 2028)

| MRR | ARR | Active subscribers | Blended LTV:CAC | CAC payback | Gross margin | Net margin |
|---:|---:|---:|---:|---:|---:|---:|
| **$4.19M** | **$50.3M** | **147,786** | **7.8×** | **1.6 months** | **86.0%** | **−31.0%** |

Unit economics are strong, but the business **never turns profitable inside its five years** and needs a modeled **$21.4M raise** to get there. Details and caveats are in [Model results](#model-results).

---

## Contents

[Quick start](#quick-start) · [Architecture](#architecture) · [Repository structure](#repository-structure) · [The dataset](#the-dataset) · [SQL layer](#sql-layer) · [Power BI report](#the-power-bi-report) · [Audit](#audit-of-the-shipped-power-bi-report-v1) · [KPI glossary](#kpi-glossary) · [Model results](#model-results) · [Security](#security-note) · [Limitations](#assumptions--limitations) · [Roadmap](#roadmap)

---

## Quick start

Tested with Python 3.12, PostgreSQL 16 and Streamlit 1.67. Run every command from the repository root.

```bash
python -m venv .venv && source .venv/bin/activate      # Windows: .venv\Scripts\activate
pip install -r requirements.txt
```

**A. Explore the data in a browser (no database needed)**

```bash
streamlit run app.py
```

**B. Build the PostgreSQL layer**

```bash
createdb saas_kpi_dashboard
psql -d saas_kpi_dashboard -f sql/saas_kpi_analytics.sql
```

The script creates the table, loads `data/Cleaned_SaaS_Metrics.csv`, builds the views and finishes with a self-check. The last line of output should read:

```
psql:sql/saas_kpi_analytics.sql:199: NOTICE:  OK: 7315 rows, 60 months, final MRR 4192220.0000
```

It is safe to re-run, and it stops at the first error. Then explore:

```sql
SELECT * FROM view_executive_kpis ORDER BY date DESC LIMIT 3;
SELECT * FROM fn_yearly_kpi_summary(2028);
SELECT date, mrr, mom_growth_pct FROM view_mrr_growth ORDER BY date DESC LIMIT 6;
```

**C. Rebuild the clean CSV from the Excel model (optional)**

```bash
python scripts/build_clean_csv.py
```

This reproduces all 7,315 rows of the committed CSV (values agree to within 0.005).

**D. Open the Power BI report**

Open `pbix/SaaS_Executive_KPI_Dashboard.pbix` in Power BI Desktop. The data is embedded, so it opens without a database. **Do not click Refresh**: the model was built against an earlier database state, and a refresh against a database built from `sql/` is not supported (see [audit finding 9](#audit-of-the-shipped-power-bi-report-v1)).

---

## Architecture

<img width="1568" height="675" alt="01_architecture" src="https://github.com/user-attachments/assets/428b26e3-7b86-45db-8430-8161b16127f1" />

| Stage | Artifact | What happens |
|---|---|---|
| 1. Model | `data/SaaS Model vCurrent.xlsx` | Assumption-driven model: subscriber growth (+10%/mo monthly plan, +7%/mo annual plan), retention (85% / 65%), pricing, CAC, payroll, COGS, taxes and a 3-statement build |
| 2. Clean | `scripts/build_clean_csv.py` | Un-pivots three sheets from wide (one column per month) to long. A development log of the parser lives in `notebooks/` |
| 3. Store | `sql/saas_kpi_analytics.sql` | Loads a narrow fact table (`date`, `sheet_source`, `metric_name`, `metric_value`) and pivots it back into analysis-ready views |
| 4. Report | `pbix/*.pbix` | Imports `saas_metrics` and 5 views from PostgreSQL, adds 6 hand-defined tables, and defines 88 DAX measures |

> **The `.pbix` is a superset of the pipeline.** Customer segments, the lead-to-paid funnel, the cash bridge, plan tiers, regions and cohort retention come from hand-defined tables or formulas inside the report, not from the CSV. The [audit](#audit-of-the-shipped-power-bi-report-v1) lists exactly which numbers are real.

---

## Repository structure

```
SaaS-KPI-Analytics/
├── README.md
├── app.py                          # Streamlit app on the clean CSV
├── requirements.txt
├── .env.example                    # PostgreSQL variables for the notebook (copy to .env)
├── data/
│   ├── SaaS Model vCurrent.xlsx    # Source model (8 sheets)
│   └── Cleaned_SaaS_Metrics.csv    # Tidy long-format output, ISO dates
├── scripts/
│   └── build_clean_csv.py          # Excel -> CSV, reproducible
├── notebooks/
│   └── saas_data_cleaning.ipynb    # Parser development log (exploratory)
├── sql/
│   └── saas_kpi_analytics.sql      # Schema, load, views, function, triggers, self-check
├── pbix/
│   └── SaaS_Executive_KPI_Dashboard.pbix
└── docs/images/                    # Screenshots and charts used here
```

---

## The dataset

`data/Cleaned_SaaS_Metrics.csv` is one tidy fact table. **Dates are ISO-8601** (`YYYY-MM-DD`), so they parse the same in PostgreSQL, pandas and Power BI.

| Date | Sheet_Source | Metric | Value |
|---|---|---|---|
| 2024-01-01 | Subscribers & Revenue | New Monthly Subscribers | 90 |
| 2024-02-01 | Subscribers & Revenue | New Monthly Subscribers | 99 |

| `Sheet_Source` | Rows | Focus | Example metrics |
|---|---:|---|---|
| `Summary Financials` | 2,820 | 3-statement financials | Revenue, COGS, OPEX, Net Income, balance sheet, cash flow |
| `Detailed Metrics` | 2,759 | Unit economics | CAC, LTV, ARPU, payback, LTV:CAC, burn multiple |
| `Subscribers & Revenue` | 1,736 | Top-line growth | New/active/churned subscribers, MRR, ARR, bookings |

The long format keeps the schema stable as metrics are added, at the cost of three traps. Every view in `sql/` and the Streamlit app handle them, and any new query should too:

1. **Some labels repeat within a sheet.** `(+) New Subscribers`, `(–) Churned Subscribers`, `Previous Month Active Subscribers`, `% growth`, `% margin` and `Annual Plan Subscriber LTV` each appear more than once, because the monthly-plan block and the annual-plan block share a label. The first copy of `(+) New Subscribers` equals `New Monthly Subscribers` and the second equals `New Annual Subscribers`. **Sum the copies; never `MAX()` them.** Summing reconciles exactly: `active(t) = active(t−1) + new − churned` holds in all 59 monthly transitions.
2. **Costs and losses are stored negative.** COGS, OPEX, Net Income and churned subscribers are all negative. `MAX(CASE … ELSE 0 END)` over them silently returns 0.
3. **Some metrics live in several sheets.** `MRR`, `ARR`, `Total Active Subscribers` and `Annual Plan Monthly Revenue` appear in two or three sheets with identical values, so summing across sheets double-counts. Filter to one `sheet_source`.

---

## SQL layer

`sql/saas_kpi_analytics.sql` is verified end to end: it runs with zero errors, can be re-run, and checks its own output (row count, subscriber-flow identity, P&L identity, final-month MRR).

| Object | Purpose |
|---|---|
| `saas_metrics` | Typed fact table (`DATE`, `NUMERIC`), loaded from the CSV |
| `view_executive_kpis` | MRR, ARR, active/new/churned subscribers, churn %, ARPU per month |
| `view_unit_economics` | ARPU, churn %, simple LTV (ARPU ÷ churn) |
| `view_financial_pnl` | Revenue, COGS, gross profit, OPEX, net income (costs as positive magnitudes) |
| `view_mrr_growth` | MRR with month-over-month growth, using `LAG()` |
| `view_monthly_revenue`, `view_subscriber_health` | Legacy views the shipped `.pbix` references by name |
| `fn_yearly_kpi_summary(year)` | Table function: average MRR, ending ARR, new and churned subscribers |
| `saas_metrics_audit` + triggers | Logs value changes and deletes, with date, sheet and metric |

Sample output for the final month (`SELECT * FROM view_executive_kpis ORDER BY date DESC LIMIT 1`):

| date | mrr | arr | active_subscribers | new | churned | churn_rate_pct | arpu |
|---|---:|---:|---:|---:|---:|---:|---:|
| 2028-12-01 | 4,192,220 | 50,306,640 | 147,786 | 27,939 | 15,436 | 11.41 | 28.37 |

---

## The Power BI report

The report has five pages: Executive Summary, Revenue & Subscribers, Unit Economics, Financials & Cash Flow, and About / Info. The Executive Summary is shown below **as shipped (v1), including the issues documented in the [audit](#audit-of-the-shipped-power-bi-report-v1)**, so do not read its headline cards as model outputs. Open the `.pbix` to see the other pages.

<img width="1200" height="675" alt="02_dashboard_executive_summary" src="https://github.com/user-attachments/assets/5ce1188a-a5d2-4cc1-88c8-f1afebca4dca" />

### How the model is wired


The four extra views join `view_executive_kpis` one-to-one on `date`, and `saas_metrics` joins it many-to-one. The six hand-defined tables have no relationships, so the Date slicer does not filter them.

### What is real and what is illustrative

| Element | Source | Status |
|---|---|---|
| MRR / subscriber **trend charts** | `saas_metrics` | Derived from the model, but plotted at 4× (finding 2) |
| Plan revenue (monthly vs annual) | `view_monthly_revenue` | Derived from the model; the Executive donut says "This Year" but shows 5-year totals (finding 8) |
| Customer segments, channels, lead-to-paid funnel | `Unit Economics Data` (6 hand-defined rows) | Illustrative |
| Cash bridge waterfall | `Cash_Bridge_Table` (5 hand-defined rows) | Illustrative |
| Plan tiers (Starter / Professional / Enterprise / Custom) | `Plan Revenue Distribution` = Total MRR × 45/30/15/10%; the treemap's $88.82M + $59.21M + $29.61M + $19.74M = the inflated $197.38M | Illustrative; the model has only two plans |
| Cohort retention heatmap | DAX: `1 − 0.05 × month index`, floor 5% | Synthetic formula, not measured retention |
| `Fin_*` cards (OpEx, burn, runway, margins) | DAX literals | Hardcoded constants |
| Insight text, health score | DAX over the above | Inherits the issues above |

---

## Audit of the shipped Power BI report (v1)

The `.pbix` in this repo is **exactly as built; nothing was patched**. Its semantic model was read directly (tables, relationships, all 88 measures and the visual bindings), so the findings below cite the DAX rather than guessing from screenshots.

| # | Finding | Evidence | Effect |
|---|---|---|---|
| 1 | **The fact table is loaded twice.** | The imported `saas_metrics` has 14,630 rows, exactly 2 × 7,315. | Every `SUM`-based measure is doubled. |
| 2 | **Cards and trend charts sum a stock over time and over duplicate rows.** | `Total MRR` = `SUM` of `MRR` over all rows. $197.38M = 4 × $49.345M (60 months × 2 sheets × 2 loads). Active subscribers: 6.99M = 4 × 1.748M. `Total ARR` = `Total MRR` × 12 = $2.37bn. The MRR and subscriber trend charts plot 4× the true monthly values (Dec 2028: $16.77M vs $4.19M; 591K vs 147.8K). `Total Net Income` of −$56.23M = 2 × the 60-month sum (−$28.12M). | Cards show $197.38M, $2.37bn, 6.99M and −$56.23M. The real final month is **$4.19M MRR** ($50.3M ARR) and **147,786** subscribers. |
| 3 | **Unit Economics cards are implicit column sums.** | The cards bind to the columns with `Sum` aggregation, not to the `AVERAGE` measures. Sums of the 6 segment rows: CAC 8,500; LTV 57,010; LTV:CAC 35.40; payback 33.40. | A 35.4× LTV:CAC and 33.4-month payback, far outside the segment rows (4–8.2×, 3–7.2 months). Even `AVERAGE` would be unweighted. |
| 4 | **The `Fin_*` measures are constants.** | `Fin_Total OpEx = 15200000`, `Fin_Monthly Burn Rate = 1800000`, `Fin_Cash Runway Mos = 18.5`, `Fin_Gross Margin % = 0.785`, `Fin_Net Margin % = -0.121`. | They cannot respond to any filter. The model says 86.0% gross margin, −31.0% net margin and $4.9M monthly OPEX in Dec 2028. |
| 5 | **The "$18–20M burn" line is a stacking artifact.** | The stacked area chart stacks revenue + OpEx + burn: 1.2 + 15.2 + 1.8 = 18.2 and 3.3 + 15.2 + 1.8 = 20.3 ($M). | The label is the stack total, not a burn rate. The burn card ($1.8M) is simply the constant above. |
| 6 | **Retention heatmap is not data.** | `Retention %` = `1.00 − (MonthIndex × 0.05)`, floored at 0.05. | Looks like cohort analysis but is a straight-line decay. |
| 7 | **Some measures are broken or misnamed.** | `NRR %` and `SaaS Quick Ratio` read `(+) New MRR` / `(–) Churned MRR`, which are not in the dataset, so they evaluate to 0. A measure named `Gross Profit` is `[SaaS LTV] − [Blended CAC]`. | Wrong or misleading if surfaced. |
| 8 | **Mixed currency and mislabeled visuals.** | Unit Economics shows ₹ with Indian digit grouping; other pages use $ or no symbol. The "Trailing 12 Months" chart plots 4 hand-defined dates (Jan–Apr 2025). The Executive Summary donut titled "Revenue Composition (This Year)" shows 5-year totals: $49.34M = $36.05M monthly plan + $13.29M annual plan. | Inconsistent or misleading labels. |
| 9 | **Refresh is unsupported.** | Queries target `localhost` / `saas_kpi_dashboard`. The model expects ISO **text** dates and two extra columns on `view_monthly_revenue` (`Cohort Month`, `Months Elapsed`) that no script in this repo creates. | The file opens with embedded data, but a refresh against a database built from `sql/` needs remapping. |

<img width="1568" height="740" alt="11_audit_cards_vs_model" src="https://github.com/user-attachments/assets/a1f3c0c3-6a47-4c86-a286-7c424fef1657" />


None of this changes the pipeline's output (the CSV and SQL views are verified), but findings 2 to 4 should be fixed before the report is shown as an executive artifact.

<details>
<summary><b>Proposed DAX fixes</b> (written from the model's structure; not yet tested in Power BI Desktop)</summary>

First reload the database once (7,315 rows) so finding 1 disappears, then:

```dax
-- Finding 2: latest-month snapshot, one sheet. Repeat the pattern for "Total Active Subscribers".
Total MRR =
VAR LastMonth = MAX ( 'public saas_metrics'[date] )
RETURN
    CALCULATE (
        SUM ( 'public saas_metrics'[metric_value] ),
        'public saas_metrics'[metric_name] = "MRR",
        'public saas_metrics'[sheet_source] = "Subscribers & Revenue",
        'public saas_metrics'[date] = LastMonth
    )

-- Finding 3: read the model's own blended values instead of summing segment rows.
-- Repeat for "Blended CAC", "Blended LTV (Monthly)", "Blended Payback Period".
Model Blended LTV:CAC =
CALCULATE (
    SUM ( 'public saas_metrics'[metric_value] ),
    'public saas_metrics'[metric_name] = "Blended LTV / CAC",
    'public saas_metrics'[sheet_source] = "Detailed Metrics",
    'public saas_metrics'[date] = MAX ( 'public saas_metrics'[date] )
)

-- Finding 4: replace the literals.
Fin_Total OpEx =
-CALCULATE (
    SUM ( 'public saas_metrics'[metric_value] ),
    'public saas_metrics'[metric_name] = "OPEX",
    'public saas_metrics'[sheet_source] = "Summary Financials"
)

Fin_Gross Margin % =
DIVIDE (
    CALCULATE ( SUM ( 'public saas_metrics'[metric_value] ), 'public saas_metrics'[metric_name] = "Gross Profit" ),
    CALCULATE ( SUM ( 'public saas_metrics'[metric_value] ), 'public saas_metrics'[metric_name] = "Revenue (MRR)" )
)
-- Fin_Net Margin %: same shape with "Net Income" in the numerator.

-- Net burn = cash consumed by operations and investing (negative cash flow, shown positive).
Fin_Monthly Burn Rate =
-CALCULATE (
    SUM ( 'public saas_metrics'[metric_value] ),
    'public saas_metrics'[metric_name] IN { "Cash from Operations", "Cash from Investing" },
    'public saas_metrics'[sheet_source] = "Summary Financials"
)
```

For finding 6, replace the decay formula with real cohort retention, or relabel the visual as illustrative.

</details>

---

## KPI glossary

| KPI | Formula | Note |
|---|---|---|
| **MRR** | Monthly-plan revenue + annual-plan revenue amortized monthly | Core recurring-revenue measure |
| **ARR** | MRR × 12 | |
| **Churn rate** | Churned subscribers ÷ **active at start of month** | `view_executive_kpis` uses the previous month's closing actives; `NULL` in month 1 |
| **ARPU** | MRR ÷ active subscribers | |
| **CAC** | Sales & marketing spend ÷ new subscribers | |
| **LTV (SQL view)** | ARPU ÷ monthly churn | Simple form: $248.64 in Dec 2028 |
| **LTV (Excel model)** | Per plan, then blended | $356.94 in Dec 2028: the average of the monthly-plan LTV ($200.00) and the annual-plan LTV ($810.69), weighted by active subscribers |
| **LTV : CAC** | LTV ÷ CAC | Rule of thumb: >3× is healthy |
| **CAC payback** | CAC ÷ (ARPU × gross margin) | Rule of thumb: <12 months is efficient |
| **Burn multiple** | Net cash burned ÷ net new ARR | Common benchmark (popularised by Bessemer): <1× excellent, 1–1.5× good, >2× needs work |
| **Gross / net margin** | (Revenue − COGS) ÷ Revenue; Net income ÷ Revenue | |
| **Runway** | Cash ÷ monthly net burn | |

---

## Model results

Computed directly from `Cleaned_SaaS_Metrics.csv` with pandas, independent of Power BI:

| Metric | Month 1 (Jan 2024) | Month 60 (Dec 2028) |
|---|---:|---:|
| MRR | $4,213 | **$4,192,220** |
| ARR | $50,550 | **$50,306,640** |
| Active subscribers | 145 | **147,786** |
| Blended CAC | $137.93 | **$45.67** |
| Blended LTV | $481.77 | **$356.94** |
| Blended LTV : CAC | 3.5× | **7.8×** |
| Blended payback | 4.7 months | **1.6 months** |
| Gross margin | 84.0% | **86.0%** |
| Net margin | −2,015% | **−31.0%** |
| Burn multiple | n/a | **2.34×** (mean over 59 months: 11.6×) |
| Ending cash | $0.94M | **$1.00M** |

| LTV vs. CAC by billing plan | Burn vs. cash balance |
|---|---|
| <img width="2200" height="1040" alt="09_csv_ltv_cac" src="https://github.com/user-attachments/assets/1ac42d45-e75c-4a23-b857-28dbc695d39c" />
 | <img width="2200" height="1040" alt="10_csv_burn_vs_cash" src="https://github.com/user-attachments/assets/d7d88b88-7444-47c3-bae5-a0ccf4fc4315" />
 |

**The honest read**

- **Strong unit economics, no profit.** Net margin improves from −2,015% to −31% but stays negative, and the average burn multiple (11.6×) says costs scale ahead of revenue.
- **The raise is an input, not a result.** `Funds to Raise` is $21,399,064 = a $20,399,064 pre-financing shortfall + the $1,000,000 minimum-cash floor. Cash drops to about $167K in Oct 2024, the raise lands in Nov 2024, and cash ends Dec 2028 at exactly the $1M floor because the raise is sized to make it so.
- **Blended LTV:CAC (7.8×) is higher than both plan ratios** (5.3× monthly, 7.2× annual). That is arithmetically valid but mixes weighting bases: blended LTV weights plans by active subscribers (25.7% annual), blended CAC by new subscribers (10.7% annual). Compare plan-level ratios when judging channel efficiency.
- **Growth is a fixed compounding rate** (+10% / +7% per month, no saturation), so 147,786 subscribers is "what the inputs imply", not a market-sized forecast.

---

## Security note

An earlier version of `notebooks/saas_data_cleaning.ipynb` contained a **hardcoded plaintext PostgreSQL password** (final cell). It is removed in this version and replaced with environment variables (`.env.example`; `.env` is git-ignored). Removing it from the file is not enough if it was ever committed:

- [ ] **Rotate the PostgreSQL password** now, since it must be treated as compromised.
- [ ] **Purge it from git history** (for example `git filter-repo --replace-text`), then force-push. Existing clones and forks keep their copies, which is another reason to rotate.
- [ ] Never commit `.env`. Use `.env.example` for the variable names only.

---

## Assumptions & limitations

- **Synthetic data.** Every figure traces to hand-set assumptions in the Excel `Assumptions` sheet (retention 85% / 65%, prices $30 / $330, CAC $100 / $200, payroll, COGS).
- **The `.pbix` is v1 and unmodified**, with the [issues above](#audit-of-the-shipped-power-bi-report-v1). The proposed DAX has not been run in Power BI Desktop.
- **Several report dimensions are illustrative** (segments, funnel, channels, plan tiers, regions, cash bridge, cohort heatmap).
- **The P&L view identity** (`gross profit − OPEX = net income`) holds because the model is loss-making in every month, so no tax is charged.
- **Mixed currency in the report** (USD model, ₹ on one page).
- **The notebook is a development log.** It re-defines the parser several times and ends with a scratch database export. Use `scripts/build_clean_csv.py` for the reproducible path.

---

## Roadmap

- [x] ISO dates in the CSV (removes a silent day/month mix-up on load)
- [x] Idempotent SQL with a self-check; fix churn, COGS, OPEX and net-income views that returned 0
- [x] Reproducible Excel → CSV script
- [x] Streamlit app fixed (path, date parsing, duplicate labels)
- [x] Remove hardcoded credential from the notebook
- [ ] Apply the DAX fixes in Power BI Desktop and reload the database once
- [ ] Replace hand-defined tables with data that is traceable to the model, or label them on-page as illustrative
- [ ] One currency and one number format across all pages
- [ ] Parameterize the Excel assumptions for scenario analysis
- [ ] CI: run `sql/saas_kpi_analytics.sql` against a PostgreSQL service container on every push
- [ ] `dbt` layer with tests in place of the SQL views

---

## Author & credits

Built by **Khusi Khanra** · [github.com/khusikhanra](https://github.com/khusikhanra)

## License

[MIT](LICENSE). The underlying financial figures are entirely synthetic.
