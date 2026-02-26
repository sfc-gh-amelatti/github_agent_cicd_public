# Snowflake Cortex Agent CI/CD

A simple CI/CD pipeline for managing Snowflake Cortex Agents via the REST API. Deploy, snapshot, and rollback agents with Git-based version control.

## Features

- **GitOps workflow**: Edit `agent_spec.json` and push to deploy
- **Automatic snapshots**: Every deploy saves the previous state
- **Diff before deploy**: See exactly what will change
- **Dry-run mode**: Preview changes without applying
- **Rollback support**: Restore any previous snapshot

## Prerequisites

- A Snowflake account with Cortex Agents enabled
- A [Programmatic Access Token (PAT)](https://docs.snowflake.com/en/user-guide/admin-programmatic-access-tokens) with appropriate permissions
- `jq` installed locally (for local script usage)

## Quick Start

### 1. Clone and configure

```bash
git clone <your-repo-url>
cd <repo-name>
```

### 2. Set up environment variables

For local usage, export these environment variables:

```bash
export SNOWFLAKE_PAT="your-programmatic-access-token"
export SNOWFLAKE_ACCOUNT_URL="https://your-account.snowflakecomputing.com"
export SNOWFLAKE_DATABASE="YOUR_DATABASE"
export SNOWFLAKE_SCHEMA="YOUR_SCHEMA"
export SNOWFLAKE_AGENT_NAME="YOUR_AGENT_NAME"
```

### 3. Edit your agent spec

Modify `agent_spec.json` with your agent configuration:

```json
{
  "comment": "",
  "profile": {
    "display_name": "my_agent"
  },
  "models": {
    "orchestration": "claude-4-sonnet"
  },
  "instructions": {
    "response": "",
    "orchestration": "",
    "system": "You are a helpful AI assistant."
  },
  "orchestration": {
    "budget": {
      "seconds": 60,
      "tokens": 10000
    }
  },
  "tools": [],
  "tool_resources": {}
}
```

### 4. Deploy

```bash
# Preview changes (dry run)
./deploy.sh --dry-run

# Deploy for real
./deploy.sh
```

## Scripts

| Script | Description |
|--------|-------------|
| `deploy.sh` | Deploy agent_spec.json to Snowflake (with automatic snapshot) |
| `snapshot.sh` | Fetch and save current live agent spec |
| `rollback.sh` | Restore agent from a previous snapshot |

## GitHub Actions Setup

To enable automated deployments via GitHub Actions:

### 1. Add repository secrets

Go to **Settings → Secrets and variables → Actions** and add:

| Secret | Description |
|--------|-------------|
| `SNOWFLAKE_PAT` | Your Snowflake Programmatic Access Token |

### 2. Add repository variables

Go to **Settings → Secrets and variables → Actions → Variables** and add:

| Variable | Example |
|----------|---------|
| `SNOWFLAKE_ACCOUNT_URL` | `https://myaccount.snowflakecomputing.com` |
| `SNOWFLAKE_DATABASE` | `MY_DATABASE` |
| `SNOWFLAKE_SCHEMA` | `MY_SCHEMA` |
| `SNOWFLAKE_AGENT_NAME` | `MY_AGENT` |

### 3. Push to deploy

Any push to `main` that modifies `agent_spec.json` will trigger a deployment.

You can also manually trigger a deployment (with optional dry-run) from the **Actions** tab.

## File Structure

```
.
├── agent_spec.json              # Your agent configuration (edit this)
├── deploy.sh                    # Deploy script
├── rollback.sh                  # Rollback script  
├── snapshot.sh                  # Manual snapshot script
├── snapshots/                   # Auto-generated snapshots (gitignored)
└── .github/workflows/
    └── deploy-agent.yml         # GitHub Actions workflow
```

## Rollback

To rollback to a previous state:

```bash
# List available snapshots
ls -lt snapshots/

# Rollback to a specific snapshot
./rollback.sh snapshots/2026-02-24T12-00-00.json
```

## Security Notes

- **Never commit your PAT** - use environment variables or GitHub Secrets
- **Snapshots are gitignored** by default - they may contain sensitive configuration
- The PAT needs appropriate permissions for the agent you're managing

## License

MIT

