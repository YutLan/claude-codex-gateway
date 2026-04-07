# codex-claude-proxy LLM Handoff

Read this first if you are an LLM or automation agent modifying this repository.

This file is intentionally generic and safe to keep in a public repository.

## One-Minute Summary

- This repo exposes local Codex as an Anthropic-compatible backend for Claude Code
- Raw `ccproxy-api` is not enough by itself
- `claude_gateway.py` is the thin compatibility layer that makes Claude Code happy
- The public local base URL is `http://127.0.0.1:8765/codex`
- The raw internal upstream is `http://127.0.0.1:8766/codex`

## What Is Repo Code vs Local Machine State

Repo-owned files:

- `<repo-root>/config.toml`
- `<repo-root>/run-ccproxy.sh`
- `<repo-root>/claude_gateway.py`
- `<repo-root>/use-with-claude-code.sh`
- `<repo-root>/install-launch-agent.sh`
- `<repo-root>/uninstall-launch-agent.sh`
- `<repo-root>/launch-agent-status.sh`
- `<repo-root>/launchd/com.local.codex-claude-proxy.plist.template`
- `<repo-root>/examples/*`

User-local state that should not be committed:

- `~/.claude/settings.json`
- project `.claude/settings.local.json`
- editor user settings
- generated `~/Library/LaunchAgents/com.local.codex-claude-proxy.plist`
- generated `<repo-root>/logs/*.log`

## Current Recommended Defaults In This Repo

Alias mapping:

- `Opus` -> `gpt-5.4`
- `Sonnet` -> `gpt-5.3-codex`
- `Haiku` -> `gpt-5.2-codex`

Important:

- this mapping does not force Claude Code to choose `Opus`
- it only defines what each Claude tier means when selected

Observed during local verification on 2026-04-07:

- real requests using `gpt-5.4` succeeded
- `/codex/v1/models` did not necessarily list `gpt-5.4`

So do not trust `/v1/models` as the sole source of truth.

## Why The Gateway Exists

The outer gateway is not optional.

Its job is to fix the last mile between Claude Code and raw `ccproxy`:

1. strip unsupported request fields like `metadata`
2. provide `POST /v1/messages/count_tokens`
3. normalize streaming deltas to Anthropic-style `text_delta`

If Claude Code starts returning empty streamed output, inspect `claude_gateway.py` first.

## Files To Read First

Read in this order:

1. `<repo-root>/tutorial-for-llms.md`
2. `<repo-root>/tutorial.md`
3. `<repo-root>/README.md`
4. `<repo-root>/run-ccproxy.sh`
5. `<repo-root>/claude_gateway.py`

## Fast Verification Commands

LaunchAgent status:

```bash
cd <repo-root>
./launch-agent-status.sh
```

Manual run:

```bash
cd <repo-root>
./run-ccproxy.sh
```

Claude CLI smoke test:

```bash
cd <repo-root>
./use-with-claude-code.sh -p "Reply with exactly OK" --output-format json
```

Gateway smoke test:

```bash
curl -sS -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{"model":"gpt-5.3-codex","max_tokens":32,"messages":[{"role":"user","content":"Reply with exactly OK"}]}'
```

`gpt-5.4` proof:

```bash
curl -sS -X POST http://127.0.0.1:8765/codex/v1/messages \
  -H 'Authorization: Bearer codex-local-proxy' \
  -H 'Content-Type: application/json' \
  -H 'anthropic-version: 2023-06-01' \
  -d '{"model":"gpt-5.4","max_tokens":32,"messages":[{"role":"user","content":"Reply with exactly OK"}]}'
```

## launchd Wiring

Generated LaunchAgent location:

```text
~/Library/LaunchAgents/com.local.codex-claude-proxy.plist
```

Behavior:

- starts on user login
- restarts on exit
- launches `<repo-root>/run-ccproxy.sh`

Useful commands:

```bash
launchctl print gui/$(id -u)/com.local.codex-claude-proxy
launchctl bootout gui/$(id -u)/com.local.codex-claude-proxy
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.local.codex-claude-proxy.plist
launchctl kickstart -k gui/$(id -u)/com.local.codex-claude-proxy
```

## VS Code Notes

The Claude Code VS Code extension can be configured in two ways:

1. via `~/.claude/settings.json`
2. via extension user settings injection

This repo includes a snippet file:

- `<repo-root>/examples/vscode-user-settings-snippet.json`

Typical extension settings involved:

- `claudeCode.disableLoginPrompt`
- `claudeCode.environmentVariables`
- `claudeCode.claudeProcessWrapper`

After changing VS Code settings, reload the window.

## Safe Change Checklist

When changing model aliases:

1. update `use-with-claude-code.sh`
2. update config example files in `examples/`
3. update docs
4. verify both CLI and VS Code behavior

When changing ports or base URLs:

1. update `config.toml`
2. update `run-ccproxy.sh`
3. update `claude_gateway.py` defaults if needed
4. update example config files
5. re-test LaunchAgent behavior

When changing gateway behavior:

1. start with `claude_gateway.py`
2. avoid patching third-party `ccproxy-api` package files
3. re-test streaming and non-streaming paths
4. re-test `claude -p`

## Known Gotchas

1. `/codex/v1/models` may lag behind real usable models
2. bearer auth is a convention here, not a hardened security boundary
3. logs may contain local machine details, so do not commit generated log files
4. user-specific editor or Claude config should stay out of the repository
