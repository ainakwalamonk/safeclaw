#!/bin/bash
set -e

echo "=== Mastra Orchestrator Setup ==="

# 0. Prerequisites
OS="$(uname -s)"

if ! command -v node &>/dev/null; then
    echo "Error: Node.js is not installed (>= 18 required)."
    case "$OS" in
        Darwin) echo "  brew install node" ;;
        Linux)  echo "  curl -fsSL https://deb.nodesource.com/setup_20.x | sudo -E bash - && sudo apt-get install -y nodejs" ;;
    esac
    echo "  Or download from https://nodejs.org"
    exit 1
fi

if ! command -v docker &>/dev/null; then
    echo "Error: Docker is not installed."
    case "$OS" in
        Darwin)
            echo "  Install Docker Desktop: https://docs.docker.com/desktop/install/mac-install/"
            echo "  Or: brew install --cask docker"
            ;;
        Linux)
            echo "  sudo apt-get update && sudo apt-get install -y docker.io docker-compose-plugin"
            echo "  sudo usermod -aG docker \$USER && newgrp docker"
            echo "  Or install Docker Desktop: https://docs.docker.com/desktop/install/linux/"
            ;;
    esac
    exit 1
fi

if ! docker compose version &>/dev/null; then
    echo "Error: Docker Compose is not available."
    case "$OS" in
        Darwin) echo "  Docker Desktop includes Compose. Update Docker Desktop or reinstall." ;;
        Linux)  echo "  sudo apt-get install -y docker-compose-plugin" ;;
    esac
    exit 1
fi

if ! docker info &>/dev/null 2>&1; then
    echo "Error: Docker daemon is not running."
    case "$OS" in
        Darwin) echo "  Open Docker Desktop and wait for it to start, then re-run this script." ;;
        Linux)  
            echo "  sudo systemctl start docker"
            echo "  If permissions are the issue, try running this script with sudo, or fix docker group: sudo usermod -aG docker \$USER && newgrp docker"
            ;;
    esac
    exit 1
fi

echo "Prerequisites OK (Docker, Docker Compose, Node.js)"

# 1. Install deps
echo "Installing dependencies..."
npm install

# 2. Ensure .env exists
if [ ! -f .env ]; then
    cp .env.example .env
    echo "Created .env from .env.example"
fi

# 3. Infrastructure — start the full Trigger.dev stack (Postgres, Redis, webapp, Electric)
echo ""
echo "Starting Trigger.dev platform + Postgres ..."
cd trigger-infra && docker compose -p trigger up -d && cd ..

echo "Waiting for Postgres ..."
until pg_isready -h localhost -p 5433 -U postgres 2>/dev/null; do sleep 1; done
echo "Postgres is ready."

# 4. Bootstrap Trigger.dev (auth + project + keys + CLI token)
if grep -q "^TRIGGER_SECRET_KEY=.\+" .env; then
    echo "Trigger.dev already configured."
else
    echo ""
    echo "Bootstrapping Trigger.dev ..."
    BOOTSTRAP_OUTPUT=$(bash trigger-infra/init-trigger.sh) || true

    TRIGGER_KEY=$(echo "$BOOTSTRAP_OUTPUT" | sed -n '1p')
    PROJECT_REF=$(echo "$BOOTSTRAP_OUTPUT" | sed -n '2p')
    ACCESS_TOKEN=$(echo "$BOOTSTRAP_OUTPUT" | sed -n '3p')

    if [ -n "$TRIGGER_KEY" ]; then
        sed -i.bak "s|^TRIGGER_SECRET_KEY=.*|TRIGGER_SECRET_KEY=$TRIGGER_KEY|" .env
        rm -f .env.bak
        echo "Trigger.dev secret key written to .env"
    else
        echo ""
        echo "Automatic Trigger.dev bootstrap did not produce a key."
        echo "You can set it manually later or re-run setup."
        read -p "Continue anyway? [Y/n]: " yn
        case $yn in
            [nN]* ) echo "Setup aborted."; exit 1 ;;
        esac
    fi

    if [ -n "$PROJECT_REF" ]; then
        sed -i.bak "s|^TRIGGER_PROJECT_REF=.*|TRIGGER_PROJECT_REF=$PROJECT_REF|" .env
        rm -f .env.bak
        # Update trigger.config.ts with the real project ref
        sed -i.bak "s|project:.*|project: \"$PROJECT_REF\",|" trigger.config.ts
        rm -f trigger.config.ts.bak
        echo "Project ref ($PROJECT_REF) written to .env and trigger.config.ts"
    fi

    if [ -n "$ACCESS_TOKEN" ]; then
        sed -i.bak "s|^TRIGGER_ACCESS_TOKEN=.*|TRIGGER_ACCESS_TOKEN=$ACCESS_TOKEN|" .env
        rm -f .env.bak
        echo "CLI access token written to .env"
    fi
fi

# 5. Ensure application database exists
echo ""
echo "Ensuring application database exists ..."
docker exec trigger-postgres-1 psql -U postgres -tc \
    "SELECT 1 FROM pg_database WHERE datname = 'mastra'" \
    | grep -q 1 \
    || docker exec trigger-postgres-1 psql -U postgres -c "CREATE DATABASE mastra;"

# 6. Migrations
echo ""
echo "Running migrations ..."
npm run db:migrate

# 7. Model configuration
if grep -q "^MODEL_ID=.\+" .env; then
    echo "Model already configured in .env"
else
    echo ""
    echo "=== Model Configuration ==="
    echo "Which AI provider are you using?"
    echo ""
    echo "  1) OpenAI"
    echo "  2) OpenRouter (access OpenAI, Anthropic, Llama, etc. via one key)"
    echo "  3) Ollama (local)"
    echo "  4) Custom OpenAI-compatible endpoint"
    echo ""
    read -p "Choose [1-4]: " choice

    case $choice in
        1)
            BASE_URL="https://api.openai.com/v1"
            read -p "OpenAI API key: " API_KEY
            read -p "Model ID (e.g. gpt-4o): " MODEL_ID
            ;;
        2)
            BASE_URL="https://openrouter.ai/api/v1"
            read -p "OpenRouter API key: " API_KEY
            read -p "Model ID (e.g. anthropic/claude-3.5-sonnet): " MODEL_ID
            ;;
        3)
            BASE_URL="http://localhost:11434/v1"
            API_KEY="ollama"
            read -p "Model ID (e.g. llama3.3): " MODEL_ID
            ;;
        4)
            read -p "Base URL: " BASE_URL
            read -p "API key: " API_KEY
            read -p "Model ID: " MODEL_ID
            ;;
    esac

    sed -i.bak "s|^AI_BASE_URL=.*|AI_BASE_URL=$BASE_URL|" .env
    sed -i.bak "s|^AI_API_KEY=.*|AI_API_KEY=$API_KEY|" .env
    sed -i.bak "s|^MODEL_ID=.*|MODEL_ID=$MODEL_ID|" .env
    rm -f .env.bak

    echo "Model configured: $MODEL_ID via $BASE_URL"
fi

# 8. Smoke test
echo ""
echo "Running smoke test ..."
npm test

echo ""
echo "=== Setup complete. Run: npm run dev ==="
