# codex-claude-proxy Implementation Tutorial

This document explains how the repository works and how to reproduce it on another machine.

## Goal

Build a local proxy that:

- looks like an Anthropic Messages API to Claude Code
- actually uses a locally logged-in Codex account underneath
- supports both streaming and non-streaming requests
- stays local to `127.0.0.1`

## High-Level Design

This project is not a full custom Anthropic-to-Codex proxy from scratch.

It is a thin wrapper around `ccproxy-api`:

1. `ccproxy-api` handles the real Codex translation layer
2. `claude_gateway.py` fixes the last Claude Code compatibility gaps
3. a few shell scripts make it easy to run from terminal, VS Code, and `launchd`

Public client flow:

```text
Claude Code -> /codex/v1/messages -> claude_gateway.py -> ccproxy-api codex plugin -> Codex upstream
```

## Open-Source-Friendly Layout

Use these generic path conventions when documenting or modifying the project:

- repo root: `<repo-root>`
- global Claude config: `~/.claude/settings.json`
- project-local Claude config: `.claude/settings.local.json`
- macOS LaunchAgent: `~/Library/LaunchAgents/com.local.codex-claude-proxy.plist`
- logs: `<repo-root>/logs/*.log`

If you need reusable examples, this repository already includes:

- `examples/global-claude-settings.example.json`
- `examples/project-settings.local.example.json`
- `examples/vscode-user-settings-snippet.json`

## Key Files

### `config.toml`

Purpose:

- configures `ccproxy-api` to expose only the Codex plugin
- binds the service to localhost
- sets a simple local bearer token convention

Important fields:

```toml
enabled_plugins = ["codex"]

[server]
host = "127.0.0.1"
port = 8765

[security]
auth_token = "codex-local-proxy"

[plugins.codex]
enabled = true
supports_streaming = true
inject_detection_payload = true
detection_home_mode = "home"
```

Notes:

- `inject_detection_payload` is the field that matters for current `ccproxy-api`
- `detection_home_mode = "home"` helps reuse the real local Codex login state

### `run-ccproxy.sh`

Purpose:

- starts raw `ccproxy` on an internal loopback port
- starts the outer gateway on the public local port
- verifies basic prerequisites before doing so

Behavior:

- raw `ccproxy`: `127.0.0.1:8766`
- public gateway: `127.0.0.1:8765`
- discovers `codex` from `PATH` or from a VS Code OpenAI extension install
- verifies `uv`, `uvx`, config file, and Codex auth presence

### `claude_gateway.py`

Purpose:

- make Claude Code requests compatible with raw `ccproxy`
- keep compatibility logic in repo code instead of patching third-party package files

Current responsibilities:

- forward `/codex/v1/models`
- forward `/codex/v1/chat/completions`
- forward `/codex/v1/messages`
- strip unsupported request fields like `metadata`, `container`, `context_management`
- add `POST /codex/v1/messages/count_tokens`
- normalize streaming `content_block_delta` events to use Anthropic-style `text_delta`

### `use-with-claude-code.sh`

Purpose:

- export the Claude Code gateway environment variables
- optionally launch `claude` immediately

Current defaults in this repository:

- `Opus` -> `gpt-5.4`
- `Sonnet` -> `gpt-5.3-codex`
- `Haiku` -> `gpt-5.2-codex`

Current behavior:

- when sourced, only exports env vars
- when executed, launches `claude`
- defaults the Claude working directory to the caller's current directory
- supports overriding with `CLAUDE_WORKDIR=/path/to/project`

### `install-launch-agent.sh`

Purpose:

- install a reusable macOS user LaunchAgent
- generate the final plist from the repo template

Implementation detail:

- builds a generic `PATH` for `launchd` from common system locations plus any discovered `uv`, `uvx`, `claude`, and `codex` directories
- avoids committing any generated plist into the repository

## Runtime Model Mapping

There are two different layers of model behavior:

### 1. Server-side fallback mapping

`ccproxy-api` already maps many incoming names onto Codex models.

Typical defaults include things like:

- `claude-*` -> `gpt-5.3-codex`
- `gpt-*` -> `gpt-5.3-codex`
- `o1-*` / `o3-*` -> `gpt-5.3-codex`

### 2. Client-side alias mapping

This repository also sets explicit Claude Code alias environment variables:

- `ANTHROPIC_DEFAULT_OPUS_MODEL`
- `ANTHROPIC_DEFAULT_SONNET_MODEL`
- `ANTHROPIC_DEFAULT_HAIKU_MODEL`

These do not force Claude Code to pick a given tier. They only define what model each built-in Claude tier points to.

Observed during local verification on 2026-04-07:

- `gpt-5.4` worked in real message requests
- `/codex/v1/models` did not always list `gpt-5.4`

So the safest rule is:

- treat `/v1/models` as advisory
- confirm with a real message request before assuming a model is unavailable

## Which Config Surfaces Must Stay In Sync

If you change the Opus/Sonnet/Haiku mapping, update all relevant surfaces:

1. `~/.claude/settings.json`
2. your project's `.claude/settings.local.json`
3. VS Code user settings if you inject env there
4. `<repo-root>/use-with-claude-code.sh`
5. the example files in `<repo-root>/examples/`
6. the documentation if defaults changed

Keys to update:

- `ANTHROPIC_DEFAULT_OPUS_MODEL`
- `ANTHROPIC_DEFAULT_SONNET_MODEL`
- `ANTHROPIC_DEFAULT_HAIKU_MODEL`
- `ANTHROPIC_DEFAULT_OPUS_MODEL_NAME`
- `ANTHROPIC_DEFAULT_SONNET_MODEL_NAME`
- `ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME`

## Why The Outer Gateway Exists

Raw `ccproxy` was close to working for Claude Code, but not fully compatible.

The outer gateway exists because Claude Code expects a few behaviors that were missing:

1. it sends fields Codex rejects, such as `metadata`
2. it calls `POST /v1/messages/count_tokens`
3. it expects specific Anthropic streaming delta shapes

Without the gateway:

- some requests fail with `400 Unsupported parameter`
- streamed text may arrive but Claude Code may not render it properly

## Minimal Reproduction Steps

### 1. Install prerequisites

Need:

- logged-in Codex CLI
- `uv` / `uvx`
- Claude Code

### 2. Create `config.toml`

Use the repo version as the baseline.

### 3. Start the proxy

```bash
cd <repo-root>
./run-ccproxy.sh
```

### 4. Point Claude Code at it

Use either:

- a global Claude config in `~/.claude/settings.json`
- a project-local `.claude/settings.local.json`
- the wrapper script `./use-with-claude-code.sh`
- VS Code extension environment injection

### 5. Verify

Model list:

```bash
curl -sS -H 'Authorization: Bearer codex-local-proxy' \
  http://127.0.0.1:8765/codex/v1/models
```

Messages request:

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

Direct `gpt-5.4` test:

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

Claude Code smoke test:

```bash
cd /path/to/project
claude -p "Reply with exactly OK"
```

## launchd Notes

The LaunchAgent is intentionally a user agent, not a system daemon.

That means:

- it starts when the user logs into macOS
- it runs in the user session
- it is appropriate for local IDE and terminal tooling

Useful commands:

```bash
launchctl print gui/$(id -u)/com.local.codex-claude-proxy
launchctl bootout gui/$(id -u)/com.local.codex-claude-proxy
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.local.codex-claude-proxy.plist
launchctl kickstart -k gui/$(id -u)/com.local.codex-claude-proxy
```

## If You Want To Open-Source This Repo

Keep these rules:

1. do not commit generated logs
2. do not commit generated plist files from `~/Library/LaunchAgents`
3. do not commit private config from `~/.claude/` or editor user settings
4. do not write machine-specific absolute paths into docs unless they are placeholders
5. prefer `<repo-root>`, `~`, and relative paths in examples

## Core Takeaway

The success of this project does not come from writing a huge custom proxy.

The important decision is architectural:

- reuse `ccproxy-api` for the hard Codex work
- keep repo-owned code limited to the Claude compatibility layer and local tooling
- push local machine details into generated files or user-local config, not into the repository
