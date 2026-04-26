# AI-Troubleshooter

Agentic AI pipeline for telecom log analysis using Kiro CLI. Correlates failures across PCG session logs and presents root cause analysis in a Streamlit dashboard.

## Pipeline

1. **run_kiro.sh** — Sends log file to `kiro-cli` for AI-driven failure analysis, outputs structured JSON
2. **store_db.py** — Ingests the JSON results into a SQLite database
3. **dashboard.py** — Streamlit dashboard to visualize root causes, impact, and recovery times

## Setup

```bash
python3 -m venv venv
source venv/bin/activate
pip install -r requirements.txt
```

## Usage

```bash
# Single log file
./pipeline.sh session-log.txt

# Multiple log files
./pipeline.sh log1.txt log2.txt
```

The dashboard launches automatically at http://localhost:8501.

## Output JSON Schema

```json
{
  "timestamp": "ISO 8601",
  "root_cause": "description",
  "impact": "what was affected",
  "components": ["affected", "components"],
  "recovery_time": "estimated duration"
}
```
