#!/usr/bin/env bash
#
# renew-token.sh — Renew EEA/Kiro JWT tokens using the refresh_token grant
#
# This script:
# 1. Reads the current refresh_token from the SSO cache
# 2. Calls the OAuth token endpoint to get a new access_token + refresh_token
# 3. Updates both the SSO cache file and the MCP config (mcp.json)
#
# Usage:
#   ~/.kiro/renew-token.sh          # Renew both SSO and MCP tokens
#   ~/.kiro/renew-token.sh --check  # Only check if token is expired (no renewal)
#
# Prerequisites: curl, python3
#

set -euo pipefail

# --- Configuration ---
TOKEN_FILE="$HOME/.aws/sso/cache/94e2dfbce0e74418a561561eafc9256743208cf87cbbdb55f792b79d38198d7e.token.json"
MCP_CONFIG="$HOME/.kiro/settings/mcp.json"
TOKEN_ENDPOINT="https://be.everyday-assistant.ericsson.net/oauth/token"
CLIENT_ID="Q_DEV_CLI_568d7e46-4c32-43fb-a960-b649fd6ac1c6"

# --- Colors ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# --- Helper functions ---
log_info()  { echo -e "${GREEN}[INFO]${NC} $*" >&2; }
log_warn()  { echo -e "${YELLOW}[WARN]${NC} $*" >&2; }
log_error() { echo -e "${RED}[ERROR]${NC} $*" >&2; }
log_header() { echo "$*" >&2; }

get_token_expiry() {
    local token_file="$1"
    local access_token
    access_token=$(TOKEN_FILE_PATH="$token_file" python3 -c "
import json, os
with open(os.environ['TOKEN_FILE_PATH']) as f:
    data = json.load(f)
print(data.get('access_token', ''))
")
    # Decode JWT payload (second segment)
    local payload
    payload=$(echo "$access_token" | cut -d. -f2 | base64 -d 2>/dev/null || true)
    echo "$payload" | python3 -c "
import json, sys
from datetime import datetime
data = json.load(sys.stdin)
exp = data.get('exp', 0)
now = datetime.now().timestamp()
remaining = exp - now
print(f'{exp}|{remaining:.0f}|{datetime.fromtimestamp(exp).strftime(\"%Y-%m-%d %H:%M:%S\")}')
"
}

check_token_status() {
    if [ ! -f "$TOKEN_FILE" ]; then
        log_error "Token file not found: $TOKEN_FILE"
        log_info "Run 'kiro-cli login' to authenticate first."
        exit 1
    fi

    local expiry_info
    expiry_info=$(get_token_expiry "$TOKEN_FILE")
    local exp_timestamp remaining exp_date
    exp_timestamp=$(echo "$expiry_info" | cut -d'|' -f1)
    remaining=$(echo "$expiry_info" | cut -d'|' -f2)
    exp_date=$(echo "$expiry_info" | cut -d'|' -f3)

    if [ "$remaining" -le 0 ]; then
        log_error "Token EXPIRED on $exp_date"
        return 1
    elif [ "$remaining" -le 86400 ]; then
        log_warn "Token expires in less than 24 hours ($exp_date)"
        return 2
    else
        local days=$((remaining / 86400))
        local hours=$(( (remaining % 86400) / 3600 ))
        log_info "Token valid — expires $exp_date (${days}d ${hours}h remaining)"
        return 0
    fi
}

refresh_sso_token() {
    # This function prints ONLY the new access_token to stdout.
    # All log messages go to stderr.

    log_info "Reading current refresh token..."

    local refresh_token
    refresh_token=$(TOKEN_FILE_PATH="$TOKEN_FILE" python3 -c "
import json, os
with open(os.environ['TOKEN_FILE_PATH']) as f:
    data = json.load(f)
print(data.get('refresh_token', ''))
")

    if [ -z "$refresh_token" ]; then
        log_error "No refresh_token found in $TOKEN_FILE"
        log_info "Run 'kiro-cli login' to re-authenticate."
        exit 1
    fi

    log_info "Requesting new token from OAuth server..."

    local response
    response=$(curl -sk -X POST "$TOKEN_ENDPOINT" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -d "grant_type=refresh_token" \
        -d "refresh_token=$refresh_token" \
        -d "client_id=$CLIENT_ID" \
        2>/dev/null)

    # Validate response and extract access_token
    local new_access_token
    new_access_token=$(echo "$response" | python3 -c "
import json, sys
try:
    data = json.load(sys.stdin)
    if 'access_token' in data:
        print(data['access_token'])
    elif 'error' in data:
        print(f'ERROR:{data[\"error\"]}:{data.get(\"error_description\", \"\")}', file=sys.stderr)
        sys.exit(1)
    else:
        print('ERROR:unknown:Unexpected response', file=sys.stderr)
        sys.exit(1)
except Exception as e:
    print(f'ERROR:parse:{e}', file=sys.stderr)
    sys.exit(1)
")

    if [ -z "$new_access_token" ]; then
        log_error "Token refresh failed — no access_token in response"
        log_info "The refresh token may have expired. Run 'kiro-cli login' to re-authenticate."
        exit 1
    fi

    # Save the full token response to the cache file
    log_info "Saving new token to $TOKEN_FILE..."
    echo "$response" | TOKEN_FILE_PATH="$TOKEN_FILE" python3 -c "
import json, sys, os
data = json.load(sys.stdin)
token_data = {
    'access_token': data['access_token'],
    'token_type': data.get('token_type', 'bearer'),
    'expires_in': data.get('expires_in', 604800),
    'refresh_token': data.get('refresh_token', ''),
    'scope': data.get('scope', '')
}
with open(os.environ['TOKEN_FILE_PATH'], 'w') as f:
    json.dump(token_data, f, indent=2)
"

    log_info "SSO token renewed successfully!"

    # Only output: the new access_token
    echo "$new_access_token"
}

update_mcp_config() {
    local new_token="$1"

    # List of files that contain EEA-KIRO-MCP token configuration
    local config_files=(
        "$HOME/.kiro/settings/mcp.json"
        "$HOME/.kiro/agents/csr_agent.json"
    )

    for config_file in "${config_files[@]}"; do
        if [ ! -f "$config_file" ]; then
            log_warn "Config not found: $config_file (skipping)"
            continue
        fi

        log_info "Updating token in $config_file..."

        NEW_TOKEN="$new_token" CONFIG_PATH="$config_file" python3 -c "
import json, os

config_path = os.environ['CONFIG_PATH']
new_token = os.environ['NEW_TOKEN']

with open(config_path) as f:
    config = json.load(f)

if 'mcpServers' in config and 'EEA-KIRO-MCP' in config['mcpServers']:
    config['mcpServers']['EEA-KIRO-MCP']['headers']['Authorization'] = f'Bearer {new_token}'
    with open(config_path, 'w') as f:
        json.dump(config, f, indent=2)
        f.write('\n')
    print(f'  Updated: {config_path}')
else:
    print(f'  Skipped (no EEA-KIRO-MCP found): {config_path}')
"
    done

    log_info "All MCP configs updated!"
}

# --- Main ---
main() {
    log_header "════════════════════════════════════════════"
    log_header "  EEA/Kiro Token Renewal"
    log_header "════════════════════════════════════════════"
    log_header ""

    # Check-only mode
    if [[ "${1:-}" == "--check" ]]; then
        check_token_status
        exit $?
    fi

    # Check current status
    check_token_status || true
    log_header ""

    # Refresh the SSO token (only the token goes to stdout)
    local new_token
    new_token=$(refresh_sso_token)

    # Update MCP config with the new token
    update_mcp_config "$new_token"

    log_header ""
    log_header "════════════════════════════════════════════"
    log_info "All tokens renewed! New expiry:"
    check_token_status
    log_header "════════════════════════════════════════════"
}

main "$@"
