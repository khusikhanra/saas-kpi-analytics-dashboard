"""Streamlit companion to the SaaS KPI pipeline.

Run from the repository root:
    streamlit run app.py

It reads data/Cleaned_SaaS_Metrics.csv directly (no database needed).
"""
from pathlib import Path

import pandas as pd
import plotly.express as px
import streamlit as st

DATA = Path(__file__).resolve().parent / "data" / "Cleaned_SaaS_Metrics.csv"
SR = "Subscribers & Revenue"  # sheet that holds the subscriber and revenue series

st.set_page_config(page_title="SaaS Executive KPI Dashboard", page_icon="📊", layout="wide")


@st.cache_data
def load_data() -> pd.DataFrame:
    df = pd.read_csv(DATA)
    df["Date"] = pd.to_datetime(df["Date"], format="%Y-%m-%d")
    return df


def monthly(df: pd.DataFrame, metric: str, sheet: str = SR) -> pd.Series:
    """One value per month. Labels that repeat inside a sheet (the monthly-plan and
    annual-plan blocks) are summed, which gives the business total."""
    part = df[(df["Metric"] == metric) & (df["Sheet_Source"] == sheet)]
    return part.groupby("Date")["Value"].sum().sort_index()


df = load_data()

st.sidebar.header("Filter options")
years = sorted(df["Date"].dt.year.unique())
selected = st.sidebar.multiselect("Select years", options=years, default=years)
view = df[df["Date"].dt.year.isin(selected)]

st.title("📊 SaaS Revenue & Retention Executive Dashboard")
st.caption("Simulated 5-year financial model. All figures are synthetic.")
st.markdown("---")

if view.empty:
    st.warning("Select at least one year.")
    st.stop()

mrr = monthly(view, "MRR")
subs = monthly(view, "Total Active Subscribers")
latest_mrr, latest_subs = mrr.iloc[-1], subs.iloc[-1]
arpu = latest_mrr / latest_subs if latest_subs else 0

c1, c2, c3, c4 = st.columns(4)
c1.metric("Current MRR", f"${latest_mrr:,.0f}")
c2.metric("Current ARR", f"${latest_mrr * 12:,.0f}")
c3.metric("Active subscribers", f"{int(latest_subs):,}")
c4.metric("ARPU (MRR per subscriber)", f"${arpu:,.2f}")
st.caption(f"Latest month in selection: {mrr.index[-1]:%b %Y}")

left, right = st.columns([2, 1])
with left:
    st.subheader("Monthly recurring revenue (MRR)")
    st.plotly_chart(px.line(mrr.reset_index(), x="Date", y="Value", markers=True,
                            labels={"Value": "MRR ($)"}), width="stretch")
with right:
    st.subheader("Revenue split by plan")
    split = pd.DataFrame({
        "Plan": ["Monthly plan", "Annual plan"],
        "Revenue": [monthly(view, "Monthly Plan Revenue").sum(),
                    monthly(view, "Annual Plan Monthly Revenue").sum()],
    })
    st.plotly_chart(px.pie(split, values="Revenue", names="Plan", hole=0.4),
                    width="stretch")

st.subheader("Customer growth: new vs churned subscribers")
flow = pd.DataFrame({
    "New": monthly(view, "(+) New Subscribers"),
    "Churned": -monthly(view, "(–) Churned Subscribers"),  # stored negative in the model
}).reset_index().melt(id_vars="Date", var_name="Flow", value_name="Subscribers")
st.plotly_chart(px.bar(flow, x="Date", y="Subscribers", color="Flow", barmode="group",
                       color_discrete_map={"New": "#2ca02c", "Churned": "#d62728"}),
                width="stretch")

with st.expander("Data explorer"):
    st.dataframe(view, width="stretch")
