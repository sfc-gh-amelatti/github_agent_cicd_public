#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------------
# snapshot.sh — Fetch and save the current live agent spec
#
# Usage:
#   ./snapshot.sh                   # saves to snapshots/<timestamp>.json
#   ./snapshot.sh my_backup.json    # saves to specified path
#
# Required env vars:
#   SNOWFLAKE_PAT           — Programmatic Access Token
#   SNOWFLAKE_ACCOUNT_URL   — e.g. https://myaccount.snowflakecomputing.com
#   SNOWFLAKE_DATABASE      — Database containing the agent
#   SNOWFLAKE_SCHEMA        — Schema containing the agent
#   SNOWFLAKE_AGENT_NAME    — Name of the agent
# ------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SNAPSHOT_DIR="${SCRIPT_DIR}/snapshots"

# --- Load configuration from environment ---
DATABASE="${SNOWFLAKE_DATABASE:?ERROR: SNOWFLAKE_DATABASE env var is required}"
SCHEMA="${SNOWFLAKE_SCHEMA:?ERROR: SNOWFLAKE_SCHEMA env var is required}"
AGENT_NAME="${SNOWFLAKE_AGENT_NAME:?ERROR: SNOWFLAKE_AGENT_NAME env var is required}"
ACCOUNT_URL="${SNOWFLAKE_ACCOUNT_URL:?ERROR: SNOWFLAKE_ACCOUNT_URL env var is required}"

BASE_URL="${ACCOUNT_URL}/api/v2/databases/${DATABASE}/schemas/${SCHEMA}/agents/${AGENT_NAME}"

if [[ -z "${SNOWFLAKE_PAT:-}" ]]; then
  echo "ERROR: SNOWFLAKE_PAT env var is not set." >&2
  exit 1
fi

if ! command -v jq &>/dev/null; then
  echo "ERROR: jq is required. Install with: brew install jq" >&2
  exit 1
fi

mkdir -p "$SNAPSHOT_DIR"

echo "==> Fetching current agent spec..."
HTTP_RESPONSE=$(curl -s -w "\n%{http_code}" -X GET "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "Authorization: Bearer ${SNOWFLAKE_PAT}")

HTTP_BODY=$(echo "$HTTP_RESPONSE" | sed '$d')
HTTP_CODE=$(echo "$HTTP_RESPONSE" | tail -1)

if [[ "$HTTP_CODE" -ne 200 ]]; then
  echo "ERROR: GET failed with HTTP ${HTTP_CODE}" >&2
  echo "$HTTP_BODY" >&2
  exit 1
fi

if [[ -n "${1:-}" ]]; then
  OUTPUT_FILE="$1"
else
  TIMESTAMP=$(date +%Y-%m-%dT%H-%M-%S)
  OUTPUT_FILE="${SNAPSHOT_DIR}/${TIMESTAMP}.json"
fi

echo "$HTTP_BODY" | jq '.' > "$OUTPUT_FILE"
echo "    Snapshot saved: ${OUTPUT_FILE}"
echo ""
echo "    To rollback to this snapshot:"
echo "    ./rollback.sh ${OUTPUT_FILE}"

