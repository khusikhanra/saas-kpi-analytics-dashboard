-- =============================================================================
-- SaaS KPI Analytics - PostgreSQL schema, load and KPI layer
--
-- Run from the REPOSITORY ROOT (the \copy path below is relative to it):
--     createdb saas_kpi_dashboard
--     psql -d saas_kpi_dashboard -f sql/saas_kpi_analytics.sql
--
-- Safe to re-run: it drops and recreates everything it owns.
-- Stops at the first error (ON_ERROR_STOP) and ends with a self-check.
-- Tested on PostgreSQL 16.
--
-- Data-model facts the views below rely on (all verified against the CSV):
--   * Costs and losses are stored NEGATIVE (COGS, OPEX, Net Income, churned
--     subscribers). Taking MAX() of them returns 0, so views use SUM().
--   * "(+) New Subscribers" and "(-) Churned Subscribers" each appear TWICE per
--     month inside 'Subscribers & Revenue' (monthly-plan block + annual-plan
--     block). The total is the SUM of both rows, never MAX().
--   * MRR, ARR, Total Active Subscribers and Annual Plan Monthly Revenue exist in
--     more than one sheet; views pin a single sheet to avoid double counting.
-- =============================================================================
\set ON_ERROR_STOP on

-- ---------- clean slate ------------------------------------------------------
DROP VIEW IF EXISTS view_mrr_growth, view_executive_kpis, view_unit_economics,
                    view_financial_pnl, view_monthly_revenue, view_subscriber_health CASCADE;
DROP FUNCTION IF EXISTS fn_yearly_kpi_summary(INT);
DROP TABLE IF EXISTS saas_metrics_audit;
DROP TABLE IF EXISTS saas_metrics CASCADE;
DROP FUNCTION IF EXISTS fn_audit_saas_metrics();

-- ---------- fact table (long / narrow) ----------------------------------------
-- No UNIQUE key on purpose: some labels legitimately repeat within a sheet.
CREATE TABLE saas_metrics (
    date          DATE           NOT NULL,
    sheet_source  VARCHAR(100)   NOT NULL,
    metric_name   VARCHAR(255)   NOT NULL,
    metric_value  NUMERIC(15, 4) NOT NULL
);

-- ISO dates (YYYY-MM-DD) in the CSV load correctly under any DateStyle.
\copy saas_metrics (date, sheet_source, metric_name, metric_value) FROM 'data/Cleaned_SaaS_Metrics.csv' WITH (FORMAT csv, HEADER true)

CREATE INDEX idx_saas_metric_date ON saas_metrics (metric_name, date);
CREATE INDEX idx_saas_date        ON saas_metrics (date);

-- ---------- views --------------------------------------------------------------
-- Column "Date" keeps its capital letter in the two legacy views because the
-- shipped .pbix references them by that name.
CREATE VIEW view_monthly_revenue AS
SELECT
    date AS "Date",
    SUM(metric_value) FILTER (WHERE metric_name = 'MRR'                         AND sheet_source = 'Subscribers & Revenue') AS mrr,
    SUM(metric_value) FILTER (WHERE metric_name = 'Monthly Plan Revenue'        AND sheet_source = 'Subscribers & Revenue') AS monthly_plan_rev,
    SUM(metric_value) FILTER (WHERE metric_name = 'Annual Plan Monthly Revenue' AND sheet_source = 'Subscribers & Revenue') AS annual_plan_rev
FROM saas_metrics
GROUP BY date;

CREATE VIEW view_subscriber_health AS
SELECT
    date AS "Date",
    SUM(metric_value) FILTER (WHERE metric_name = 'Total Active Subscribers' AND sheet_source = 'Subscribers & Revenue') AS active_subscribers,
    SUM(metric_value) FILTER (WHERE metric_name = '(+) New Subscribers')      AS new_subscribers,
    -SUM(metric_value) FILTER (WHERE metric_name = '(–) Churned Subscribers') AS churned_subscribers
FROM saas_metrics
WHERE sheet_source = 'Subscribers & Revenue'
GROUP BY date;

-- Executive KPIs. churn_rate_pct = churned / ACTIVE AT START OF MONTH
-- (previous month's closing actives); NULL for the first month.
CREATE VIEW view_executive_kpis AS
WITH m AS (
    SELECT
        date,
        SUM(metric_value) FILTER (WHERE metric_name = 'MRR'                      AND sheet_source = 'Subscribers & Revenue') AS mrr,
        SUM(metric_value) FILTER (WHERE metric_name = 'Total Active Subscribers' AND sheet_source = 'Subscribers & Revenue') AS active_subscribers,
        SUM(metric_value) FILTER (WHERE metric_name = '(+) New Subscribers')      AS new_subscribers,
        -SUM(metric_value) FILTER (WHERE metric_name = '(–) Churned Subscribers') AS churned_subscribers
    FROM saas_metrics
    WHERE sheet_source = 'Subscribers & Revenue'
    GROUP BY date
)
SELECT
    date,
    mrr,
    mrr * 12 AS arr,
    active_subscribers,
    new_subscribers,
    churned_subscribers,
    ROUND((churned_subscribers / NULLIF(LAG(active_subscribers) OVER (ORDER BY date), 0) * 100)::NUMERIC, 2) AS churn_rate_pct,
    ROUND((mrr / NULLIF(active_subscribers, 0))::NUMERIC, 2) AS arpu
FROM m;

-- Simple LTV = ARPU / monthly churn. This is NOT the Excel model's
-- "Blended LTV" (which weights the two plans separately); see the README.
CREATE VIEW view_unit_economics AS
SELECT
    date,
    arpu,
    churn_rate_pct,
    ROUND((arpu / NULLIF(churn_rate_pct / 100, 0))::NUMERIC, 2) AS estimated_ltv_usd
FROM view_executive_kpis;

-- P&L. Costs are shown as positive magnitudes; net_income keeps its sign
-- (negative = loss). Identities: revenue - cogs = gross_profit,
-- gross_profit - opex = net_income (while the model pays no tax).
CREATE VIEW view_financial_pnl AS
SELECT
    date,
    SUM(metric_value) FILTER (WHERE metric_name = 'Revenue (MRR)') AS revenue,
    -SUM(metric_value) FILTER (WHERE metric_name = 'COGS')         AS cogs,
    SUM(metric_value) FILTER (WHERE metric_name = 'Gross Profit')  AS gross_profit,
    -SUM(metric_value) FILTER (WHERE metric_name = 'OPEX')         AS opex,
    SUM(metric_value) FILTER (WHERE metric_name = 'Net Income')    AS net_income
FROM saas_metrics
WHERE sheet_source = 'Summary Financials'
GROUP BY date;

CREATE VIEW view_mrr_growth AS
SELECT
    date,
    mrr,
    LAG(mrr) OVER (ORDER BY date) AS prev_mrr,
    ROUND(((mrr - LAG(mrr) OVER (ORDER BY date)) / NULLIF(LAG(mrr) OVER (ORDER BY date), 0) * 100)::NUMERIC, 2) AS mom_growth_pct
FROM view_executive_kpis;

-- ---------- parameterised summary (a function: procedures cannot return rows) --
CREATE FUNCTION fn_yearly_kpi_summary(p_year INT)
RETURNS TABLE (year INT, avg_monthly_mrr NUMERIC, ending_arr NUMERIC,
               total_new_subscribers NUMERIC, total_churned_subscribers NUMERIC)
LANGUAGE sql STABLE AS $$
    SELECT
        EXTRACT(YEAR FROM date)::INT,
        ROUND(AVG(mrr), 2),
        (ARRAY_AGG(arr ORDER BY date DESC))[1],
        SUM(new_subscribers),
        SUM(churned_subscribers)
    FROM view_executive_kpis
    WHERE EXTRACT(YEAR FROM date) = p_year
    GROUP BY EXTRACT(YEAR FROM date);
$$;

-- ---------- audit trail for edits / deletes -------------------------------------
CREATE TABLE saas_metrics_audit (
    log_id       SERIAL PRIMARY KEY,
    action_type  VARCHAR(20),
    changed_by   VARCHAR(50),
    changed_at   TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    metric_date  DATE,
    sheet_source VARCHAR(100),
    metric_name  VARCHAR(255),
    old_value    NUMERIC(15, 4),
    new_value    NUMERIC(15, 4)
);

CREATE FUNCTION fn_audit_saas_metrics() RETURNS TRIGGER AS $$
BEGIN
    INSERT INTO saas_metrics_audit (action_type, changed_by, metric_date, sheet_source, metric_name, old_value, new_value)
    VALUES (TG_OP, CURRENT_USER, OLD.date, OLD.sheet_source, OLD.metric_name, OLD.metric_value,
            CASE WHEN TG_OP = 'UPDATE' THEN NEW.metric_value END);
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_saas_metrics_audit_upd
AFTER UPDATE ON saas_metrics
FOR EACH ROW WHEN (OLD.metric_value IS DISTINCT FROM NEW.metric_value)
EXECUTE FUNCTION fn_audit_saas_metrics();

CREATE TRIGGER trg_saas_metrics_audit_del
AFTER DELETE ON saas_metrics
FOR EACH ROW EXECUTE FUNCTION fn_audit_saas_metrics();

-- ---------- self-check (fails loudly if the load or the views are wrong) ----------
DO $$
DECLARE
    n_rows INT; n_months INT; bad_flow INT; bad_pnl INT; last_mrr NUMERIC;
BEGIN
    SELECT COUNT(*), COUNT(DISTINCT date) INTO n_rows, n_months FROM saas_metrics;
    IF n_rows <> 7315 OR n_months <> 60 THEN
        RAISE EXCEPTION 'Load check failed: % rows / % months (expected 7315 / 60)', n_rows, n_months;
    END IF;

    -- active(t) = active(t-1) + new - churned, for every month after the first
    SELECT COUNT(*) INTO bad_flow FROM (
        SELECT active_subscribers
               - (LAG(active_subscribers) OVER (ORDER BY date) + new_subscribers - churned_subscribers) AS diff
        FROM view_executive_kpis) t
    WHERE ABS(diff) > 0.0001;
    IF bad_flow <> 0 THEN RAISE EXCEPTION 'Subscriber-flow identity broken in % months', bad_flow; END IF;

    SELECT COUNT(*) INTO bad_pnl FROM view_financial_pnl
    WHERE ABS(revenue - cogs - gross_profit) > 0.01 OR ABS(gross_profit - opex - net_income) > 0.01;
    IF bad_pnl <> 0 THEN RAISE EXCEPTION 'P&L identity broken in % months', bad_pnl; END IF;

    SELECT mrr INTO last_mrr FROM view_executive_kpis ORDER BY date DESC LIMIT 1;
    IF last_mrr <> 4192220 THEN RAISE EXCEPTION 'Unexpected final-month MRR: %', last_mrr; END IF;

    RAISE NOTICE 'OK: % rows, % months, final MRR %', n_rows, n_months, last_mrr;
END $$;
