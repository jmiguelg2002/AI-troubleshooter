import streamlit as st
import sqlite3
import pandas as pd
import os
import json

st.set_page_config(page_title="PCG Troubleshooting Dashboard", layout="wide")

DIR = os.path.dirname(os.path.abspath(__file__))
DB = os.path.join(DIR, "failures.db")


@st.cache_data(ttl=10)
def load_data():
    conn = sqlite3.connect(DB)
    df = pd.read_sql_query(
        "SELECT * FROM failures WHERE root_cause IS NOT NULL AND root_cause != ''",
        conn
    )
    conn.close()
    return df


def clean_field(x):
    """Try to normalize JSON strings or raw values"""
    if pd.isna(x):
        return "unknown"
    try:
        val = json.loads(x)
        if isinstance(val, list):
            return ", ".join(map(str, val))
        return str(val)
    except Exception:
        return str(x)


df = load_data()

st.title("📊 PCG Troubleshooting Dashboard")

if df.empty:
    st.warning("No data yet. Run pipeline first.")
    st.stop()

# Clean fields
df["root_cause"] = df["root_cause"].apply(clean_field)
df["impact"] = df["impact"].apply(clean_field)
df["components"] = df["components"].apply(clean_field)

# Optional numeric recovery time
df["recovery_time_num"] = pd.to_numeric(df["recovery_time"], errors="coerce")

# =========================
# KPIs
# =========================
col1, col2, col3 = st.columns(3)
col1.metric("Total Incidents", len(df))
col2.metric("Unique Root Causes", df["root_cause"].nunique())
col3.metric("Avg Recovery Time", round(df["recovery_time_num"].mean(), 2) if df["recovery_time_num"].notna().any() else "N/A")

# =========================
# Filters
# =========================
st.sidebar.header("Filters")

selected_component = st.sidebar.selectbox(
    "Component",
    ["All"] + sorted(df["components"].unique())
)

if selected_component != "All":
    df = df[df["components"] == selected_component]

# =========================
# Table
# =========================
st.subheader("📄 RCA Records")
st.dataframe(df, use_container_width=True)

# =========================
# Charts
# =========================
col1, col2 = st.columns(2)

with col1:
    st.subheader("📈 Top Root Causes")
    st.bar_chart(df["root_cause"].value_counts())

with col2:
    st.subheader("💥 Impact Summary")
    st.bar_chart(df["impact"].value_counts())

st.subheader("⏱ Recovery Time Distribution")
if df["recovery_time_num"].notna().any():
    st.bar_chart(df["recovery_time_num"].value_counts().sort_index())
else:
    st.info("No numeric recovery time data available")
