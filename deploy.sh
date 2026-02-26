#!/usr/bin/env bash
set -euo pipefail

# ------------------------------------------------------------------
# deploy.sh — Deploy a Snowflake Cortex Agent via REST API PUT
#
# Usage:
#   ./deploy.sh                 # full deploy
#   ./deploy.sh --dry-run       # snapshot + diff only, no PUT
#
# Required env vars:
#   SNOWFLAKE_PAT           — Programmatic Access Token
#   SNOWFLAKE_ACCOUNT_URL   — e.g. https://myaccount.snowflakecomputing.com
#   SNOWFLAKE_DATABASE      — Database containing the agent
#   SNOWFLAKE_SCHEMA        — Schema containing the agent
#   SNOWFLAKE_AGENT_NAME    — Name of the agent
# ------------------------------------------------------------------

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SPEC_FILE="${SCRIPT_DIR}/agent_spec.json"
SNAPSHOT_DIR="${SCRIPT_DIR}/snapshots"

# --- Load configuration from environment ---
DATABASE="${SNOWFLAKE_DATABASE:?ERROR: SNOWFLAKE_DATABASE env var is required}"
SCHEMA="${SNOWFLAKE_SCHEMA:?ERROR: SNOWFLAKE_SCHEMA env var is required}"
AGENT_NAME="${SNOWFLAKE_AGENT_NAME:?ERROR: SNOWFLAKE_AGENT_NAME env var is required}"
ACCOUNT_URL="${SNOWFLAKE_ACCOUNT_URL:?ERROR: SNOWFLAKE_ACCOUNT_URL env var is required}"

BASE_URL="${ACCOUNT_URL}/api/v2/databases/${DATABASE}/schemas/${SCHEMA}/agents/${AGENT_NAME}"

DRY_RUN=false
if [[ "${1:-}" == "--dry-run" ]]; then
  DRY_RUN=true
  echo "==> DRY RUN mode — no changes will be applied"
fi

# --- Validate prerequisites ---
if [[ -z "${SNOWFLAKE_PAT:-}" ]]; then
  echo "ERROR: SNOWFLAKE_PAT env var is not set." >&2
  echo "Create a PAT in Snowsight: User Menu → Settings → Programmatic Access Tokens" >&2
  exit 1
fi

if ! command -v jq &>/dev/null; then
  echo "ERROR: jq is required. Install with: brew install jq" >&2
  exit 1
fi

if [[ ! -f "$SPEC_FILE" ]]; then
  echo "ERROR: agent_spec.json not found at ${SPEC_FILE}" >&2
  exit 1
fi

# Validate JSON syntax
if ! jq empty "$SPEC_FILE" 2>/dev/null; then
  echo "ERROR: agent_spec.json is not valid JSON" >&2
  exit 1
fi

mkdir -p "$SNAPSHOT_DIR"

AUTH_HEADER="Authorization: Bearer ${SNOWFLAKE_PAT}"

# --- Step 1: Snapshot current live agent ---
echo "==> Fetching current agent spec from Snowflake..."
HTTP_RESPONSE=$(curl -s -w "\n%{http_code}" -X GET "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER")

HTTP_BODY=$(echo "$HTTP_RESPONSE" | sed '$d')
HTTP_CODE=$(echo "$HTTP_RESPONSE" | tail -1)

if [[ "$HTTP_CODE" -ne 200 ]]; then
  echo "ERROR: GET failed with HTTP ${HTTP_CODE}" >&2
  echo "$HTTP_BODY" >&2
  exit 1
fi

TIMESTAMP=$(date +%Y-%m-%dT%H-%M-%S)
SNAPSHOT_FILE="${SNAPSHOT_DIR}/${TIMESTAMP}.json"
echo "$HTTP_BODY" | jq '.' > "$SNAPSHOT_FILE"
echo "    Snapshot saved: ${SNAPSHOT_FILE}"

# --- Step 2: Diff current vs desired ---
echo ""
echo "==> Comparing live agent vs agent_spec.json..."

# Extract just the mutable fields from the live spec for comparison
LIVE_SPEC=$(echo "$HTTP_BODY" | jq '{
  comment,
  profile,
  models,
  instructions,
  orchestration,
  tools,
  tool_resources
}' 2>/dev/null || echo "$HTTP_BODY")

DESIRED_SPEC=$(jq '{
  comment,
  profile,
  models,
  instructions,
  orchestration,
  tools,
  tool_resources
}' "$SPEC_FILE")

if [[ "$LIVE_SPEC" == "$DESIRED_SPEC" ]]; then
  echo "    No changes detected. Agent is already up to date."
  exit 0
fi

echo "    Changes detected:"
diff <(echo "$LIVE_SPEC" | jq -S .) <(echo "$DESIRED_SPEC" | jq -S .) || true
echo ""

# --- Step 3: Deploy via PUT ---
if [[ "$DRY_RUN" == true ]]; then
  echo "==> DRY RUN complete. No changes applied."
  echo "    To deploy, run: ./deploy.sh"
  exit 0
fi

echo "==> Deploying agent update via PUT..."
PUT_RESPONSE=$(curl -s -w "\n%{http_code}" -X PUT "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER" \
  --data @"$SPEC_FILE")

PUT_BODY=$(echo "$PUT_RESPONSE" | sed '$d')
PUT_CODE=$(echo "$PUT_RESPONSE" | tail -1)

if [[ "$PUT_CODE" -ge 200 && "$PUT_CODE" -lt 300 ]]; then
  echo "    PUT succeeded (HTTP ${PUT_CODE})"
else
  echo "ERROR: PUT failed with HTTP ${PUT_CODE}" >&2
  echo "$PUT_BODY" >&2
  exit 1
fi

# --- Step 4: Verify ---
echo ""
echo "==> Verifying deployment..."
VERIFY_RESPONSE=$(curl -s -w "\n%{http_code}" -X GET "$BASE_URL" \
  --header "Content-Type: application/json" \
  --header "Accept: application/json" \
  --header "$AUTH_HEADER")

VERIFY_BODY=$(echo "$VERIFY_RESPONSE" | sed '$d')
VERIFY_CODE=$(echo "$VERIFY_RESPONSE" | tail -1)

if [[ "$VERIFY_CODE" -ne 200 ]]; then
  echo "WARNING: Verification GET failed with HTTP ${VERIFY_CODE}" >&2
  echo "$VERIFY_BODY" >&2
  exit 1
fi

VERIFY_SPEC=$(echo "$VERIFY_BODY" | jq '{
  comment,
  profile,
  models,
  instructions,
  orchestration,
  tools,
  tool_resources
}' 2>/dev/null || echo "$VERIFY_BODY")

if [[ "$VERIFY_SPEC" == "$DESIRED_SPEC" ]]; then
  echo "    Verification passed. Agent is now up to date."
else
  echo "WARNING: Post-deploy spec does not match agent_spec.json." >&2
  echo "    This may be due to server-side normalization of the spec." >&2
  echo "    Diff:" >&2
  diff <(echo "$DESIRED_SPEC" | jq -S .) <(echo "$VERIFY_SPEC" | jq -S .) || true
fi

echo ""
echo "==> Deploy complete."
echo "    Agent:    ${DATABASE}.${SCHEMA}.${AGENT_NAME}"
echo "    Snapshot: ${SNAPSHOT_FILE}"
echo "    Rollback: ./rollback.sh ${SNAPSHOT_FILE}"

