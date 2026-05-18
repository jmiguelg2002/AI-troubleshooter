#!/bin/bash

RAW_OUTPUT="output_raw.txt"
OUTPUT_JSON="output.json"

if [ -z "$1" ]; then
  echo "Usage: ./run_kiro.sh <file> [file2 ...] (logs and/or pcap traces)"
  exit 1
fi

# Pre-process pcap/pcapng files into readable text
CONTEXT_FILES=()
TEMP_FILES=()
for f in "$@"; do
  case "$f" in
    *.pcap|*.pcapng)
      txt="${f%.*}.decoded.txt"
      {
        echo "=== PACKET SUMMARY ==="
        tshark -t ad -r "$f" 2>/dev/null | head -2000
        echo ""
        echo "=== PROTOCOL ERRORS & RETRANSMISSIONS ==="
        tshark -t ad -r "$f" -Y "tcp.analysis.retransmission || tcp.analysis.lost_segment || tcp.analysis.duplicate_ack || icmpv6.type" 2>/dev/null | head -1000
        echo ""
        echo "=== GTP/PFCP/DIAMETER SIGNALING ==="
        tshark -t ad -r "$f" -Y "gtp || gtpv2 || pfcp || diameter || radius" 2>/dev/null | head -1000
        echo ""
        echo "=== TCP RESETS & CONNECTION ISSUES ==="
        tshark -t ad -r "$f" -Y "tcp.flags.reset==1 || tcp.flags.fin==1" 2>/dev/null | head -500
        echo ""
        echo "=== EXPERT INFO (WARNINGS/ERRORS) ==="
        tshark -r "$f" -z "expert,error" -q 2>/dev/null | head -250
        tshark -r "$f" -z "expert,warn" -q 2>/dev/null | head -250
      } > "$txt"
      CONTEXT_FILES+=("$txt")
      TEMP_FILES+=("$txt")
      ;;
    *)
      CONTEXT_FILES+=("$f")
      ;;
  esac
done

# Build the input for kiro-cli: context commands first, then the prompt as one block
{
  for f in "${CONTEXT_FILES[@]}"; do
    echo "/context add $f"
  done
  # Single prompt with no blank lines (use \n in the text, not actual newlines that kiro-cli splits on)
  cat <<'PROMPT'
You are a telecom log and packet capture analysis agent. Analyze the provided logs and/or pcap traces and return ONLY a valid JSON array. No markdown, no explanations, no ANSI codes, no code fences. Correlate findings across logs and pcap data when both are provided. For pcap traces, look for protocol errors, retransmissions, connection resets, GTP tunnel failures, PFCP signaling issues, and abnormal packet patterns. Each element must have these exact fields: {"timestamp": "ISO 8601 timestamp of the event", "root_cause": "brief root cause description", "impact": "what was affected", "components": ["list", "of", "affected", "components"], "recovery_time": "estimated recovery duration"}. Return ONLY the JSON array. Start with [ and end with ]. Nothing else.
PROMPT
} | kiro-cli > "$RAW_OUTPUT" 2>/dev/null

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

# Clean up decoded temp files
for f in "${TEMP_FILES[@]}"; do
  rm -f "$f"
done

echo "✅ Analysis saved to $OUTPUT_JSON"
