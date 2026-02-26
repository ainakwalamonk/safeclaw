# Bare Infrastructure: Mastra + Trigger.dev

Provider-agnostic starter kit wiring [Mastra](https://mastra.ai) and [Trigger.dev](https://trigger.dev) together. Multi-agent pipelines with retries, task chaining, and durable execution out of the box.

---

## What This Is

- **Mastra** — agents and tools. Each agent has an `AGENT.md` (system prompt) and a `.ts` file.
- **Trigger.dev** — durable tasks. Failed pipelines retry from the failed step, not the beginning.
- **Express** — HTTP interface to trigger pipelines.
- **Postgres** — backs both the Trigger.dev platform and your application schema.

Included example: a **Planner** agent breaks down a prompt, a **Reviewer** agent critiques the plan. Two agents, one pipeline, durable retryable tasks.

---

## Prerequisites

- Node.js >= 18
- Docker with Docker Compose

The setup script checks for these and gives OS-specific install instructions if anything is missing.

---

## Setup

```bash
./setup.sh
```

This will:
1. Check prerequisites (Docker, Docker Compose, Node.js)
2. Install npm dependencies
3. Start Trigger.dev platform + Postgres via Docker (webapp, postgres, redis, electric)
4. Bootstrap Trigger.dev — user, org, project, `TRIGGER_SECRET_KEY`, project ref, and CLI access token (fully automated, no browser)
5. Write the project `externalRef` into `trigger.config.ts` so the CLI can find the project
6. Create the application database and run migrations
7. Prompt for AI provider config (OpenAI, OpenRouter, Ollama, or custom endpoint)
8. Run smoke tests

Trigger.dev dashboard: `http://localhost:3040`

### What the bootstrap does

The Trigger.dev CLI requires three things to work with a self-hosted instance:

| What | Where it goes | How setup gets it |
|---|---|---|
| **Secret key** (`tr_dev_...`) | `.env` as `TRIGGER_SECRET_KEY` | Queried from `RuntimeEnvironment` table |
| **Project ref** (`proj_...`) | `.env` as `TRIGGER_PROJECT_REF` + `trigger.config.ts` | Queried from `Project.externalRef` |
| **CLI access token** (`tr_pat_...`) | `.env` as `TRIGGER_ACCESS_TOKEN` + CLI config file | Minted via sha256 hash + aes-256-gcm encryption, inserted into `PersonalAccessToken` table |

The CLI config is written to `~/Library/Preferences/trigger/default.json` (macOS) or `~/.config/trigger/default.json` (Linux) to support the `self-hosted` profile.

### Manual Configuration

1. `cp .env.example .env`
2. `cd trigger-infra && docker compose -p trigger up -d`
3. Open `http://localhost:3040`, sign in (magic link in `docker logs trigger-webapp-1`), create a project
4. Copy the dev secret key into `TRIGGER_SECRET_KEY` in `.env`
5. Get the project ref from Settings > Project and set `TRIGGER_PROJECT_REF` in `.env`
6. Update `project` in `trigger.config.ts` to match the project ref
7. Set `AI_BASE_URL`, `AI_API_KEY`, and `MODEL_ID`
8. `docker exec trigger-postgres-1 psql -U postgres -c "CREATE DATABASE mastra;"`
9. `npm run db:migrate`
10. `npx trigger.dev login -a http://localhost:3040`

---

## Running

```bash
npm run dev
```

Starts the Express server and Trigger.dev worker concurrently.

```bash
# Trigger the example pipeline
curl -X POST http://localhost:3000/pipeline \
  -H "Content-Type: application/json" \
  -d '{"prompt": "Build a URL shortener service"}'

# Health check
curl http://localhost:3000/health

# Test infrastructure with the dummy task (no AI needed)
npm run trigger:test
```

---

## Architecture

```
.env.example              # Template — setup.sh creates .env from this
setup.sh                  # One-command setup: infra + bootstrap + config
trigger.config.ts         # Trigger.dev project config (project ref set by setup)
trigger-infra/
  docker-compose.yml      # Postgres, Redis, webapp, Electric
  .env                    # Local-dev secrets (safe to commit)
  init-trigger.sh         # Automated bootstrap (auth + project + keys + CLI token)

src/
  config/model.ts         # Model config — reads AI_BASE_URL, AI_API_KEY, MODEL_ID
  agents/
    planner/
      AGENT.md            # System prompt
      planner.ts          # Agent definition
    reviewer/
      AGENT.md
      reviewer.ts
  tools/
    sqlQuery.ts           # Read-only SQL query tool
  mastra/
    index.ts              # Mastra instance — agent registry
  pipelines/
    example.ts            # Plan → review pipeline
    tasks/
      dummy-task.ts       # Infrastructure test task (no AI dependency)
      plan-task.ts        # Trigger.dev task: planner agent
      review-task.ts      # Trigger.dev task: reviewer agent
  trigger/
    index.ts              # Task registry for the Trigger.dev worker
  app/
    index.ts              # Express server: /health + /pipeline

scripts/
  migrate.ts              # Database migration runner (tracked, runs once per file)
  test-trigger.ts         # Fires dummy-task via API and polls for completion
db/migrations/            # SQL migrations
tests/smoke.test.ts       # Verifies env, model, and agents load
```

---

## Adding an Agent

1. Create `src/agents/<name>/AGENT.md` with the system prompt
3. Create `src/agents/<name>/<name>.ts`:

```ts
import { Agent } from "@mastra/core/agent";
import { model } from "../../config/model.js";

const instructions = `
# My Agent
System prompt details here...
`;

export const myAgent = new Agent({ 
    id: "my-agent", 
    name: "My Agent", 
    instructions, 
    model 
});
```

> [!TIP]
> **Why embed instructions?** Trigger.dev v3 bundles code for its worker. Embedding instructions as a string ensure the agent is self-contained and avoids `ENOENT` errors when the worker tries to find external `.md` files.

3. Register in `src/mastra/index.ts`:

```ts
import { myAgent } from "../agents/<name>/<name>.js";
export const mastra = new Mastra({ agents: { ..., myAgent } });
```

---

## Adding a Tool

1. Create `src/tools/<toolName>.ts`:

```ts
import { createTool } from "@mastra/core/tools";
import { z } from "zod";

export const myTool = createTool({
  id: "my-tool",
  description: "What it does",
  inputSchema: z.object({ input: z.string() }),
  execute: async ({ context: { input } }) => {
    return { result: "..." };
  },
});
```

2. Pass to any agent: `tools: { myTool }`

---

## Creating a Pipeline

1. Create a task in `src/pipelines/tasks/<task-name>.ts`:

```ts
import { task } from "@trigger.dev/sdk/v3";
import { mastra } from "../../mastra/index.js";

export const myTask = task({
  id: "my-task",
  retry: { maxAttempts: 3, minTimeoutInMs: 1000, factor: 2 },
  run: async (payload: { input: string }) => {
    const agent = mastra.getAgent("myAgent");
    const response = await agent.generate(payload.input);
    return response.text;
  },
});
```

2. Export from `src/trigger/index.ts`
3. Chain in a pipeline: `taskA.triggerAndWait()` → pass result to `taskB.triggerAndWait()`

---

## Environment Variables

| Variable | Description |
|---|---|
| `DATABASE_URL` | Postgres connection string |
| `AI_BASE_URL` | OpenAI-compatible base URL |
| `AI_API_KEY` | API key for your provider |
| `MODEL_ID` | Model identifier (e.g. `gpt-4o`, `llama3.3`) |
| `TRIGGER_SECRET_KEY` | Trigger.dev dev secret key (auto-extracted by setup) |
| `TRIGGER_PROJECT_REF` | Trigger.dev project ref (auto-extracted by setup) |
| `TRIGGER_ACCESS_TOKEN` | CLI personal access token (auto-generated by setup) |
| `TRIGGER_API_URL` | Trigger.dev API URL (default: `http://localhost:3040`) |

---

## Development Best Practices

### Node.js ESM & Environment Variables
This project uses **ESM**. In ESM, static `import` statements are hoisted above any code execution, including `dotenv.config()`.
- **The Problem**: Modules checking for env vars at the top level will fail if imported statically.
- **The Solution**: Use the `--env-file=.env` flag in all run/test commands (wired into `package.json` scripts).

### Version Pinning
The Trigger.dev SDK and CLI are pinned to `3.3.17` to match the self-hosted v3 platform. Do not upgrade these without also upgrading the Docker images to avoid API compatibility issues.

---
---

## Troubleshooting

### Docker Permissions (Linux)
If you see errors like `Docker daemon is not running` or `permission denied` when running `./setup.sh`:
1. Try running the setup script with sudo: `sudo ./setup.sh`
2. Or fix your docker group permissions:
   ```bash
   sudo usermod -aG docker $USER
   newgrp docker
   ```

### Trigger.dev Version Mismatches
Ensure `package.json` keeps `@trigger.dev/*` pinned to `3.3.17`. Using newer versions with the current self-hosted Docker images will cause 404 or 401 errors as the API interfaces have changed in newer releases.

## Stopping Infrastructure

```bash
cd trigger-infra && docker compose -p trigger down
```

Preserves all data. Next `docker compose -p trigger up -d` resumes where you left off.

```bash
# DESTRUCTIVE — wipes everything, requires re-running setup.sh
cd trigger-infra && docker compose -p trigger down -v
```
