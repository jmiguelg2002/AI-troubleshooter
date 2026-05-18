import json
import sqlite3
from datetime import datetime, UTC

DB = "failures.db"
INPUT = "output.json"

with open(INPUT) as f:
    data = json.load(f)

if not isinstance(data, list):
    data = [data]

if not data:
    print("⚠️  No records found in output.json")
    exit(0)

# Map common alternate field names to our schema
def normalize(rec):
    def pick(rec, *keys):
        for k in keys:
            v = rec.get(k)
            if v:
                return json.dumps(v) if isinstance(v, (list, dict)) else str(v)
        return ""

    return (
        pick(rec, "timestamp"),
        pick(rec, "root_cause", "event", "detail", "finding"),
        pick(rec, "impact", "session_impact", "detail", "severity"),
        pick(rec, "components", "affected_components", "service", "source"),
        pick(rec, "recovery_time", "recovery_time_sec", "expires"),
    )

conn = sqlite3.connect(DB)
cur = conn.cursor()

cur.execute("""
CREATE TABLE IF NOT EXISTS failures (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    timestamp TEXT,
    root_cause TEXT,
    impact TEXT,
    components TEXT,
    recovery_time TEXT,
    ingested_at TEXT
)
""")

now = datetime.now(UTC).isoformat()
inserted = 0
skipped = 0
for rec in data:
    ts, rc, impact, comp, rt = normalize(rec)
    if not rc:
        continue
    # Normalize timestamp to minute-level for dedup (LLM varies precision across runs)
    ts_minute = ts[:16] if len(ts) >= 16 else ts
    cur.execute(
        "SELECT 1 FROM failures WHERE timestamp LIKE ? || '%'",
        (ts_minute,),
    )
    if cur.fetchone():
        skipped += 1
        continue
    cur.execute("""
    INSERT INTO failures (timestamp, root_cause, impact, components, recovery_time, ingested_at)
    VALUES (?, ?, ?, ?, ?, ?)
    """, (ts, rc, impact, comp, rt, now))
    inserted += 1

conn.commit()
conn.close()
print(f"✅ Stored {inserted} record(s) in {DB}" + (f" ({skipped} duplicate(s) skipped)" if skipped else ""))
