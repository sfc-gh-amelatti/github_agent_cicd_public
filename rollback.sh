#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------------
# rollback.sh — Restore agent from a previous snapshot
#
# Usage:
#   ./rollback.sh snapshots/2026-02-24T12-00-00.json
#
# Required env vars:
#   SNOWFLAKE_PAT           — Programmatic Access Token
#   SNOWFLAKE_ACCOUNT_URL   — e.g. https://myaccount.snowflakecomputing.com
#   SNOWFLAKE_DATABASE      — Database containing the agent
#   SNOWFLAKE_SCHEMA        — Schema containing the agent
#   SNOWFLAKE_AGENT_NAME    — Name of the agent
# ------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Load configuration from environment ---
DATABASE="${SNOWFLAKE_DATABASE:?ERROR: SNOWFLAKE_DATABASE env var is required}"
SCHEMA="${SNOWFLAKE_SCHEMA:?ERROR: SNOWFLAKE_SCHEMA env var is required}"
AGENT_NAME="${SNOWFLAKE_AGENT_NAME:?ERROR: SNOWFLAKE_AGENT_NAME env var is required}"
ACCOUNT_URL="${SNOWFLAKE_ACCOUNT_URL:?ERROR: SNOWFLAKE_ACCOUNT_URL env var is required}"

BASE_URL="${ACCOUNT_URL}/api/v2/databases/${DATABASE}/schemas/${SCHEMA}/agents/${AGENT_NAME}"

if [[ -z "${1:-}" ]]; then
  echo "Usage: ./rollback.sh <snapshot_file>" >&2
  echo "" >&2
  echo "Available snapshots:" >&2
  ls -1t "${SCRIPT_DIR}/snapshots/"*.json 2>/dev/null || echo "  (none found)" >&2
  exit 1
fi

SNAPSHOT_FILE="$1"

if [[ ! -f "$SNAPSHOT_FILE" ]]; then
  echo "ERROR: Snapshot file not found: ${SNAPSHOT_FILE}" >&2
  exit 1
fi

if [[ -z "${SNOWFLAKE_PAT:-}" ]]; then
  echo "ERROR: SNOWFLAKE_PAT env var is not set." >&2
  exit 1
fi

if ! command -v jq &>/dev/null; then
  echo "ERROR: jq is required. Install with: brew install jq" >&2
  exit 1
fi

if ! jq empty "$SNAPSHOT_FILE" 2>/dev/null; then
  echo "ERROR: Snapshot file is not valid JSON" >&2
  exit 1
fi

AUTH_HEADER="Authorization: Bearer ${SNOWFLAKE_PAT}"

# Snapshot current state before rolling back
SNAPSHOT_DIR="${SCRIPT_DIR}/snapshots"
mkdir -p "$SNAPSHOT_DIR"

echo "==> Saving current state before rollback..."
CURRENT_RESPONSE=$(curl -s -w "\n%{http_code}" -X GET "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER")

CURRENT_BODY=$(echo "$CURRENT_RESPONSE" | sed '$d')
CURRENT_CODE=$(echo "$CURRENT_RESPONSE" | tail -1)

if [[ "$CURRENT_CODE" -eq 200 ]]; then
  PRE_ROLLBACK="${SNAPSHOT_DIR}/pre-rollback-$(date +%Y-%m-%dT%H-%M-%S).json"
  echo "$CURRENT_BODY" | jq '.' > "$PRE_ROLLBACK"
  echo "    Pre-rollback snapshot: ${PRE_ROLLBACK}"
else
  echo "WARNING: Could not snapshot current state (HTTP ${CURRENT_CODE})" >&2
fi

# Extract only the mutable fields from the snapshot for the PUT payload
ROLLBACK_PAYLOAD=$(jq '{
  comment,
  profile,
  models,
  instructions,
  orchestration,
  tools,
  tool_resources
}' "$SNAPSHOT_FILE")

echo ""
echo "==> Rolling back to: ${SNAPSHOT_FILE}"
echo "==> Applying via PUT..."

PUT_RESPONSE=$(curl -s -w "\n%{http_code}" -X PUT "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER" \
  --data "$ROLLBACK_PAYLOAD")

PUT_BODY=$(echo "$PUT_RESPONSE" | sed '$d')
PUT_CODE=$(echo "$PUT_RESPONSE" | tail -1)

if [[ "$PUT_CODE" -ge 200 && "$PUT_CODE" -lt 300 ]]; then
  echo "    Rollback succeeded (HTTP ${PUT_CODE})"
else
  echo "ERROR: Rollback PUT failed with HTTP ${PUT_CODE}" >&2
  echo "$PUT_BODY" >&2
  exit 1
fi

# Verify
echo ""
echo "==> Verifying rollback..."
VERIFY_RESPONSE=$(curl -s -w "\n%{http_code}" -X GET "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER")

VERIFY_CODE=$(echo "$VERIFY_RESPONSE" | tail -1)

if [[ "$VERIFY_CODE" -eq 200 ]]; then
  echo "    Verification passed (HTTP ${VERIFY_CODE})"
else
  echo "WARNING: Verification GET returned HTTP ${VERIFY_CODE}" >&2
fi

echo ""
echo "==> Rollback complete."
echo "    Agent: ${DATABASE}.${SCHEMA}.${AGENT_NAME}"
echo "    Restored from: ${SNAPSHOT_FILE}"

