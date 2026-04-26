#!/bin/bash

LOG_FILE=$1
RAW_OUTPUT="output_raw.txt"
OUTPUT_JSON="output.json"

if [ -z "$LOG_FILE" ]; then
  echo "Usage: ./run_kiro.sh <log_file>"
  exit 1
fi

# Run kiro-cli analysis, capture raw output
kiro-cli <<EOF > "$RAW_OUTPUT" 2>/dev/null
/context add $LOG_FILE

You are a telecom log analysis agent. Analyze the log and return ONLY a valid JSON array. No markdown, no explanations, no ANSI codes, no code fences.

Each element must have these exact fields:
{
  "timestamp": "ISO 8601 timestamp of the event",
  "root_cause": "brief root cause description",
  "impact": "what was affected",
  "components": ["list", "of", "affected", "components"],
  "recovery_time": "estimated recovery duration"
}

Return ONLY the JSON array. Start with [ and end with ]. Nothing else.
EOF

# Strip ANSI escape codes, then extract the JSON array
sed 's/\x1b\[[0-9;]*m//g' "$RAW_OUTPUT" \
  | python3 -c "
import sys, json, re

raw = sys.stdin.read()

# Find the outermost JSON array
start = raw.find('[')
if start == -1:
    # Try finding a JSON object instead
    start = raw.find('{')
    if start == -1:
        print('[]')
        sys.exit(0)
    # Find matching closing brace
    depth = 0
    for i in range(start, len(raw)):
        if raw[i] == '{': depth += 1
        elif raw[i] == '}': depth -= 1
        if depth == 0:
            candidate = raw[start:i+1]
            break
    else:
        print('[]')
        sys.exit(0)
    # Wrap single object in array
    obj = json.loads(candidate)
    print(json.dumps([obj], indent=2))
    sys.exit(0)

# Find matching closing bracket
depth = 0
for i in range(start, len(raw)):
    if raw[i] == '[': depth += 1
    elif raw[i] == ']': depth -= 1
    if depth == 0:
        candidate = raw[start:i+1]
        break
else:
    print('[]')
    sys.exit(0)

data = json.loads(candidate)
if not isinstance(data, list):
    data = [data]
print(json.dumps(data, indent=2))
" > "$OUTPUT_JSON"

echo "✅ Analysis saved to $OUTPUT_JSON"
