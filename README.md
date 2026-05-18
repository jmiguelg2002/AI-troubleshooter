# Agentic AI Troubleshooting Tool README

## Purpose

It's an automated pipeline that uses an AI agent (Kiro CLI) to analyze telecom log files and pcap traces, extract root cause analysis (RCA) information, store it in a database, and
display it on a dashboard.

## Pipeline Flow

Log files → Kiro AI analysis → JSON extraction → SQLite storage → Streamlit dashboard


The main components:

1. pipeline.sh — The orchestrator. Takes one or more log files as input, sets up a Python venv, backs up the
database, then loops through each log file calling the analysis and storage steps. Finally launches the
dashboard.

2. run_kiro.sh — The AI analysis step. Feeds a log file to kiro-cli with a prompt instructing it to act as a
telecom log analysis agent. It asks for structured JSON output with fields like timestamp, root_cause,
impact, components, and recovery_time. Then it strips ANSI codes and extracts the JSON array from the raw
output into output.json.

3. store_db.py — Reads output.json, normalizes the fields, deduplicates by timestamp (minute-level), and
inserts new records into a SQLite database (failures.db).

4. dashboard.py — A Streamlit web app that reads from failures.db and displays KPIs (total incidents, unique
root causes, avg recovery time), filterable tables, and bar charts of top root causes, impact summaries,
and recovery time distribution.

## In short

It's a proof-of-concept for using an AI agent as an automated log troubleshooter — feed it raw telecom
logs, get structured incident data out, and visualize trends.
