# Codex Claude Proxy

Run Claude Code against your local Codex login through an Anthropic-compatible localhost gateway.

![Core architecture](./assets/core-idea.svg)

This repository turns a locally authenticated Codex session into a Claude Code-compatible API endpoint, without patching Claude Code itself and without exposing the service beyond `127.0.0.1`.

It is built around two layers:

1. `ccproxy-api` does the real Codex protocol bridge
2. `claude_gateway.py` adds the small compatibility fixes Claude Code expects

Highlights:

- works with Claude Code CLI and the VS Code Claude Code extension
- supports streaming and non-streaming Anthropic Messages requests
- adds the missing `count_tokens` endpoint Claude Code expects
- keeps machine-specific setup out of the repository via local config and generated LaunchAgent files

The public Claude-facing base URL is:

```text
http://127.0.0.1:8765/codex
```

## Repository Layout

- `config.toml`: local `ccproxy` config
- `run-ccproxy.sh`: starts raw `ccproxy` plus the outer Claude-compatible gateway
- `claude_gateway.py`: compatibility layer for Claude Code
- `use-with-claude-code.sh`: exports Claude Code env vars and can launch `claude`
- `install-launch-agent.sh`: installs a macOS user LaunchAgent
- `uninstall-launch-agent.sh`: unloads and removes the LaunchAgent
- `launch-agent-status.sh`: prints `launchd` status and recent logs
- `examples/`: reusable config snippets for Claude Code and VS Code
- `tutorial.md`: implementation walkthrough
- `tutorial-for-llms.md`: fast handoff notes for future LLMs editing this setup

## Prerequisites

- Codex is installed and already logged in
- `~/.codex/auth.json` exists
- `uv` and `uvx` are installed
- Claude Code is installed

Claude Code native install:

```bash
curl -fsSL https://claude.ai/install.sh | bash
claude --version
```

## Start The Proxy Manually

```bash
cd codex-claude-proxy
./run-ccproxy.sh
```

The script starts:

- raw `ccproxy` on `127.0.0.1:8766`
- the outer Claude-facing gateway on `127.0.0.1:8765`

## Run It As A macOS LaunchAgent

If you want the proxy to start automatically when you log into macOS:

```bash
cd codex-claude-proxy
./install-launch-agent.sh
```

This creates:

```text
~/Library/LaunchAgents/com.local.codex-claude-proxy.plist
```

Useful commands:

```bash
cd codex-claude-proxy
./launch-agent-status.sh
./uninstall-launch-agent.sh
```

Logs are written to:

```text
<repo-root>/logs/launchd.stdout.log
<repo-root>/logs/launchd.stderr.log
```

Do not run `./run-ccproxy.sh` in another terminal at the same time or the ports will conflict.

## Configure Claude Code

There are three common configuration surfaces:

1. Global Claude config: `~/.claude/settings.json`
2. Project-local Claude config: `.claude/settings.local.json`
3. VS Code user settings for the Claude Code extension

Example files are included:

- `examples/global-claude-settings.example.json`
- `examples/project-settings.local.example.json`
- `examples/vscode-user-settings-snippet.json`

Recommended defaults in this repository:

- `Opus` -> `gpt-5.4`
- `Sonnet` -> `gpt-5.3-codex`
- `Haiku` -> `gpt-5.2-codex`

Notes:

- These are alias mappings, not forced model selections
- If Claude Code is still set to `Sonnet`, requests will still hit `gpt-5.3-codex`
- During local testing on 2026-04-07, `gpt-5.4` worked in real requests even when `/v1/models` did not list it

## Use With Claude Code CLI

```bash
cd codex-claude-proxy
./use-with-claude-code.sh
```

You can also source it:

```bash
cd codex-claude-proxy
source ./use-with-claude-code.sh
claude
```

Behavior:

- when sourced, it only exports environment variables
- when executed directly, it launches `claude` in the current directory by default
- override the working directory with `CLAUDE_WORKDIR=/path/to/project`

Exported values:

```bash
ANTHROPIC_BASE_URL=http://127.0.0.1:8765/codex
ANTHROPIC_AUTH_TOKEN=codex-local-proxy
ANTHROPIC_API_KEY=codex-local-proxy
ANTHROPIC_DEFAULT_OPUS_MODEL=gpt-5.4
ANTHROPIC_DEFAULT_SONNET_MODEL=gpt-5.3-codex
ANTHROPIC_DEFAULT_HAIKU_MODEL=gpt-5.2-codex
```

## Smoke Tests

List models:

```bash
curl -sS -H 'Authorization: Bearer codex-local-proxy' \
  http://127.0.0.1:8765/codex/v1/models
```

Anthropic Messages request:

```bash
curl -sS -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{
    "model": "gpt-5.3-codex",
    "max_tokens": 64,
    "messages": [
      {"role": "user", "content": "Reply with exactly OK"}
    ]
  }'
```

Direct `gpt-5.4` proof:

```bash
curl -sS -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{
    "model": "gpt-5.4",
    "max_tokens": 64,
    "messages": [
      {"role": "user", "content": "Reply with exactly OK"}
    ]
  }'
```

Streaming test:

```bash
curl -sN -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{
    "model": "gpt-5.3-codex",
    "max_tokens": 64,
    "stream": true,
    "messages": [
      {"role": "user", "content": "Reply with exactly OK"}
    ]
  }'
```

Claude Code non-interactive smoke test:

```bash
cd /path/to/project
claude -p "Reply with exactly OK"
```

## Important Notes

- The proxy is intentionally bound to `127.0.0.1`
- Do not expose it publicly without adding real authentication and network protection
- In local testing with `ccproxy-api 0.2.7`, bearer auth was not a strong boundary on every route
- The outer gateway is required because Claude Code sends fields raw Codex rejects and expects `count_tokens`
- Streaming normalization is required so Claude Code can consume assistant text deltas correctly

## Publishing This Repository

Before pushing to GitHub:

1. Keep personal config in `~/.claude/` and local editor settings out of the repo
2. Do not commit generated logs from `logs/`
3. Do not commit generated LaunchAgent files from `~/Library/LaunchAgents/`
4. Prefer placeholders like `<repo-root>` and `~` in documentation instead of machine-specific absolute paths
