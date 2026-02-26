#!/bin/bash
# init-trigger.sh — bootstrap Trigger.dev: create user, org, project, extract keys.
# Called by setup.sh after docker compose up.
# Outputs three lines to stdout on success:
#   line 1: TRIGGER_SECRET_KEY
#   line 2: TRIGGER_PROJECT_REF (externalRef)
#   line 3: TRIGGER_ACCESS_TOKEN (CLI PAT)
set -e

WEBAPP_URL="http://localhost:3040"
ADMIN_EMAIL="admin@trigger.local"
COOKIE_JAR=$(mktemp /tmp/trigger-cookies.XXXXXX)
MAX_WAIT=120
RETRY_SLEEP=3

cleanup() { rm -f "$COOKIE_JAR"; }
trap cleanup EXIT

log() { echo "[init-trigger] $*" >&2; }

# ── Step 1: Wait for Trigger.dev webapp ──────────────────────────────────────

log "Waiting for webapp at $WEBAPP_URL ..."
elapsed=0
until curl -sf "$WEBAPP_URL" >/dev/null 2>&1; do
    elapsed=$((elapsed + RETRY_SLEEP))
    if [ $elapsed -ge $MAX_WAIT ]; then
        log "ERROR: webapp did not become ready within ${MAX_WAIT}s"
        exit 1
    fi
    sleep $RETRY_SLEEP
done
log "Webapp is up."

# ── Step 2: Request magic link via /login/magic ──────────────────────────────

log "Requesting magic link for $ADMIN_EMAIL ..."
curl -s -X POST "$WEBAPP_URL/login/magic" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    -d "email=$(printf '%s' "$ADMIN_EMAIL" | sed 's/@/%40/g')&action=send" \
    -o /dev/null 2>&1

# ── Step 3: Extract magic link from docker logs ─────────────────────────────

log "Extracting magic link from container logs ..."

CONTAINER=""
for pattern in "webapp" "trigger.*web" "trigger.*app"; do
    CONTAINER=$(docker ps --format '{{.Names}}' | grep -E "$pattern" | head -1) || true
    [ -n "$CONTAINER" ] && break
done

if [ -z "$CONTAINER" ]; then
    log "ERROR: Could not find Trigger.dev webapp container."
    docker ps --format '  {{.Names}}  {{.Image}}' >&2
    exit 1
fi
log "Using container: $CONTAINER"

MAGIC_URL=""
retries=0
max_retries=30
while [ -z "$MAGIC_URL" ] && [ $retries -lt $max_retries ]; do
    MAGIC_URL=$(docker logs "$CONTAINER" 2>&1 | grep -oE "http://[^ \"']*/magic\?token=[^ \"']*" | tail -1) || true
    if [ -z "$MAGIC_URL" ]; then
        retries=$((retries + 1))
        sleep 2
    fi
done

if [ -z "$MAGIC_URL" ]; then
    log "ERROR: Magic link not found in logs after $((max_retries * 2))s."
    docker logs "$CONTAINER" 2>&1 | tail -15 >&2
    exit 1
fi

log "Found magic link."

# ── Step 4: Complete auth ────────────────────────────────────────────────────

log "Completing authentication ..."
curl -s -c "$COOKIE_JAR" -b "$COOKIE_JAR" -L "$MAGIC_URL" -o /dev/null 2>&1
log "Auth complete."

# ── Step 5: Confirm basic details ────────────────────────────────────────────

log "Submitting user details ..."
curl -s -X POST "$WEBAPP_URL/confirm-basic-details" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    -d "name=Admin&email=$(printf '%s' "$ADMIN_EMAIL" | sed 's/@/%40/g')&confirmEmail=$(printf '%s' "$ADMIN_EMAIL" | sed 's/@/%40/g')" \
    -o /dev/null 2>&1

# ── Step 6: Create organization ──────────────────────────────────────────────

log "Creating organization ..."
ORG_REDIRECT=$(curl -s -X POST "$WEBAPP_URL/orgs/new" \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
    -d "orgName=default" \
    -o /dev/null -w "%{redirect_url}" 2>&1)

if [ -z "$ORG_REDIRECT" ]; then
    log "WARNING: org creation did not redirect. Trying to find org slug..."
    ORG_SLUG=""
else
    ORG_SLUG=$(echo "$ORG_REDIRECT" | grep -oE '/orgs/[^/]+' | sed 's|/orgs/||')
    log "Organization created: $ORG_SLUG"
fi

# ── Step 7: Create project ───────────────────────────────────────────────────

if [ -n "$ORG_SLUG" ]; then
    log "Creating project ..."
    curl -s -X POST "$WEBAPP_URL/orgs/$ORG_SLUG/projects/new" \
        -H "Content-Type: application/x-www-form-urlencoded" \
        -c "$COOKIE_JAR" -b "$COOKIE_JAR" \
        -d "projectName=bare-infrastructure&projectVersion=v3" \
        -o /dev/null 2>&1
    log "Project created."
    sleep 2
fi

# ── Step 8: Extract TRIGGER_SECRET_KEY from database ─────────────────────────

log "Querying database for secret key ..."

SECRET_KEY=""
PG_CONTAINER=$(docker ps --format '{{.Names}}' | grep -E 'postgres' | head -1) || true

if [ -n "$PG_CONTAINER" ]; then
    SECRET_KEY=$(docker exec "$PG_CONTAINER" \
        psql -U postgres -d postgres -t -A \
        -c "SELECT \"apiKey\" FROM \"RuntimeEnvironment\" WHERE type = 'DEVELOPMENT' LIMIT 1" \
        2>/dev/null | head -1) || true
fi

# Fallback: try local psql
if [ -z "$SECRET_KEY" ]; then
    SECRET_KEY=$(psql "postgresql://postgres:postgres@localhost:5433/postgres" -t -A \
        -c "SELECT \"apiKey\" FROM \"RuntimeEnvironment\" WHERE type = 'DEVELOPMENT' LIMIT 1" \
        2>/dev/null | head -1) || true
fi

if [ -z "$SECRET_KEY" ]; then
    log ""
    log "Could not extract the secret key automatically."
    log "The Trigger.dev platform is running. Complete setup manually:"
    log ""
    log "  1. Open $WEBAPP_URL"
    log "  2. Check docker logs for the magic link:  docker logs $CONTAINER 2>&1 | grep magic"
    log "  3. Log in, create a project, copy the secret key from Settings > API Keys"
    log "  4. Set TRIGGER_SECRET_KEY=<your_key> in .env"
    log ""
    exit 1
fi

log "Secret key extracted: ${SECRET_KEY:0:12}..."

# ── Step 9: Extract project externalRef ───────────────────────────────────────
# The CLI needs the externalRef (e.g. proj_xxx), not the project name or slug.

PROJECT_REF=""
if [ -n "$PG_CONTAINER" ]; then
    PROJECT_REF=$(docker exec "$PG_CONTAINER" \
        psql -U postgres -d postgres -t -A \
        -c "SELECT \"externalRef\" FROM \"Project\" LIMIT 1" \
        2>/dev/null | head -1) || true
fi

if [ -n "$PROJECT_REF" ]; then
    log "Project ref extracted: $PROJECT_REF"
else
    log "WARNING: Could not extract project externalRef from database."
fi

# ── Step 10: Generate CLI personal access token ──────────────────────────────
# The trigger.dev CLI needs its own auth token (separate from the project secret key).
# We mint one directly in the database and inject the CLI config file.

log "Generating CLI personal access token ..."

PAT_TOKEN="tr_pat_$(openssl rand -hex 20)"
USER_ID=$(docker exec "$PG_CONTAINER" \
    psql -U postgres -d postgres -t -A \
    -c "SELECT id FROM \"User\" LIMIT 1" 2>/dev/null) || true

ENCRYPTION_KEY=$(docker exec "$(docker ps --format '{{.Names}}' | grep -E 'webapp' | head -1)" \
    printenv ENCRYPTION_KEY 2>/dev/null) || true

if [ -n "$USER_ID" ] && [ -n "$ENCRYPTION_KEY" ]; then
    # Use Node.js to compute sha256 hash and aes-256-gcm encrypted token
    CRYPTO_OUTPUT=$(node -e "
const crypto = require('node:crypto');
const token = process.argv[1];
const key = process.argv[2];

const hashed = crypto.createHash('sha256').update(token).digest('hex');

const nonce = crypto.randomBytes(12);
const cipher = crypto.createCipheriv('aes-256-gcm', key, nonce);
const encrypted = cipher.update(token, 'utf8', 'hex') + cipher.final('hex');
const tag = cipher.getAuthTag().toString('hex');
const encJson = JSON.stringify({ nonce: nonce.toString('hex'), ciphertext: encrypted, tag: tag });

console.log(hashed);
console.log(encJson);
" "$PAT_TOKEN" "$ENCRYPTION_KEY" 2>/dev/null) || true

    if [ -n "$CRYPTO_OUTPUT" ]; then
        HASHED_TOKEN=$(echo "$CRYPTO_OUTPUT" | head -1)
        ENCRYPTED_TOKEN=$(echo "$CRYPTO_OUTPUT" | tail -1)
        PAT_ID="pat_$(openssl rand -hex 12)"
        OBFUSCATED="tr_pat_****$(echo "$PAT_TOKEN" | tail -c 5)"
        NOW=$(date -u +"%Y-%m-%dT%H:%M:%S.000")

        docker exec "$PG_CONTAINER" \
            psql -U postgres -d postgres -c "
                INSERT INTO \"PersonalAccessToken\" (id, name, \"userId\", \"obfuscatedToken\", \"encryptedToken\", \"hashedToken\", \"createdAt\", \"updatedAt\")
                VALUES ('$PAT_ID', 'cli-auto', '$USER_ID', '$OBFUSCATED', '$ENCRYPTED_TOKEN'::jsonb, '$HASHED_TOKEN', '$NOW', '$NOW')
                ON CONFLICT (\"hashedToken\") DO NOTHING;
            " >/dev/null 2>&1 || true

        log "CLI token generated: ${PAT_TOKEN:0:16}..."

        # Inject into Trigger.dev CLI config (OS-aware path)
        case "$(uname -s)" in
            Darwin) TRIGGER_CONFIG_DIR="$HOME/Library/Preferences/trigger" ;;
            *)      TRIGGER_CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/trigger" ;;
        esac

        mkdir -p "$TRIGGER_CONFIG_DIR"

        # CLI v3.3.17 on macOS reads default.json (v1 flat format), not config.json
        # Merge the self-hosted profile into any existing profiles to avoid clobbering cloud logins.
        DEFAULT_JSON="$TRIGGER_CONFIG_DIR/default.json"
        node -e "
const fs = require('fs');
const p = '$DEFAULT_JSON';
let cfg = {};
try { cfg = JSON.parse(fs.readFileSync(p, 'utf8')); } catch {}
cfg['self-hosted'] = { accessToken: '$PAT_TOKEN', apiUrl: '$WEBAPP_URL' };
fs.writeFileSync(p, JSON.stringify(cfg, null, 2));
" 2>/dev/null || true
        log "CLI config written to $DEFAULT_JSON"
    else
        log "WARNING: Could not generate CLI token (crypto failed). Run: npx trigger.dev login -a $WEBAPP_URL"
    fi
else
    log "WARNING: Could not generate CLI token (missing user or encryption key). Run: npx trigger.dev login -a $WEBAPP_URL"
fi

# ── Output values for setup.sh (one per line) ────────────────────────────────
echo "$SECRET_KEY"
echo "${PROJECT_REF:-}"
echo "${PAT_TOKEN:-}"
exit 0
