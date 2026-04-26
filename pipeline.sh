#!/bin/bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
cd "$DIR"

# ============================
# Logging (captures everything)
# ============================
LOG_FILE="pipeline_$(date +%Y%m%d_%H%M%S).log"
exec > >(tee -a "$LOG_FILE") 2>&1

echo "======================================"
echo "🚀 PCG Troubleshooting Pipeline START"
echo "🕒 $(date)"
echo "📄 Log file: $LOG_FILE"
echo "======================================"

# ============================
# Input validation
# ============================
if [ $# -eq 0 ]; then
  echo "❌ Usage: ./pipeline.sh <log_file> [log_file2 ...]"
  exit 1
fi

# ============================
# Ensure Python environment
# ============================
if ! command -v python3 &>/dev/null; then
  echo "❌ python3 is not installed"
  exit 1
fi

# ============================
# Create venv if missing
# ============================
if [ ! -d "$DIR/venv" ]; then
  echo "📦 Creating virtual environment..."
  python3 -m venv venv
fi

# ============================
# Activate venv
# ============================
source "$DIR/venv/bin/activate"

# ============================
# Upgrade pip safely
# ============================
python -m pip install --upgrade pip >/dev/null 2>&1 || true

# ============================
# Install dependencies if needed
# ============================
if ! python -c "import streamlit, pandas" 2>/dev/null; then
  echo "📦 Installing required dependencies..."
  pip install streamlit pandas
fi

# ============================
# Backup DB before run
# ============================
if [ -f failures.db ]; then
  BACKUP="failures_backup_$(date +%Y%m%d_%H%M%S).db"
  cp failures.db "$BACKUP"
  echo "💾 Backup created: $BACKUP"
fi

# ============================
# Process logs (parallel-safe optional)
# ============================
for LOG_FILE in "$@"; do
  if [ ! -f "$LOG_FILE" ]; then
    echo "⚠️  File not found: $LOG_FILE (skipping)"
    continue
  fi

  echo ""
  echo "🔍 =============================="
  echo "🔍 Analyzing: $LOG_FILE"
  echo "🔍 =============================="

  START_TIME=$(date +%s)

  # Run KIRO analysis
  bash run_kiro.sh "$LOG_FILE"

  echo "🗄  Storing results in DB..."
  python store_db.py

  END_TIME=$(date +%s)
  DURATION=$((END_TIME - START_TIME))

  echo "⏱ Completed in ${DURATION}s for $LOG_FILE"

done

# ============================
# Summary
# ============================
echo ""
echo "======================================"
echo "✅ Pipeline execution completed"
echo "🕒 $(date)"
echo "📊 Total log file: $LOG_FILE"
echo "======================================"

# ============================
# Launch Streamlit dashboard
# ============================
echo "📊 Launching dashboard..."

streamlit run dashboard.py --server.headless true
