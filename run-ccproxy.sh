#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_FILE="${CONFIG_FILE:-$ROOT_DIR/config.toml}"
AUTH_FILE="${AUTH_FILE:-$HOME/.codex/auth.json}"
LISTEN_HOST="${LISTEN_HOST:-127.0.0.1}"
LISTEN_PORT="${LISTEN_PORT:-8765}"
UPSTREAM_HOST="${UPSTREAM_HOST:-127.0.0.1}"
UPSTREAM_PORT="${UPSTREAM_PORT:-8766}"
UPSTREAM_BASE_URL="http://$UPSTREAM_HOST:$UPSTREAM_PORT/codex"

find_codex_bin_dir() {
  if command -v codex >/dev/null 2>&1; then
    dirname "$(command -v codex)"
    return 0
  fi

  local found
  found="$(find "$HOME/.vscode/extensions" -path '*/openai.chatgpt-*/bin/macos-aarch64/codex' -print 2>/dev/null | head -n 1 || true)"
  if [[ -n "$found" ]]; then
    dirname "$found"
    return 0
  fi

  return 1
}

if ! command -v uvx >/dev/null 2>&1; then
  echo "uvx not found. Install uv first: https://docs.astral.sh/uv/" >&2
  exit 1
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "uv not found. Install uv first: https://docs.astral.sh/uv/" >&2
  exit 1
fi

if [[ ! -f "$CONFIG_FILE" ]]; then
  echo "ccproxy config not found: $CONFIG_FILE" >&2
  exit 1
fi

if [[ ! -f "$AUTH_FILE" ]]; then
  echo "Codex auth file not found: $AUTH_FILE" >&2
  echo "Log into Codex first so ccproxy can reuse ~/.codex/auth.json." >&2
  exit 1
fi

CODEX_BIN_DIR="${CODEX_BIN_DIR:-}"
if [[ -z "$CODEX_BIN_DIR" ]]; then
  if ! CODEX_BIN_DIR="$(find_codex_bin_dir)"; then
    echo "Codex CLI binary not found. Set CODEX_BIN_DIR manually." >&2
    exit 1
  fi
fi

export PATH="$CODEX_BIN_DIR:$PATH"

if ! command -v claude >/dev/null 2>&1; then
  echo "claude not found in PATH." >&2
  echo "Install Claude Code first: curl -fsSL https://claude.ai/install.sh | bash" >&2
fi

echo "Starting Codex proxy on http://$LISTEN_HOST:$LISTEN_PORT"
echo "Codex auth: $AUTH_FILE"
echo "Codex binary dir: $CODEX_BIN_DIR"
echo "Claude gateway base URL: http://$LISTEN_HOST:$LISTEN_PORT/codex"
echo "Raw ccproxy upstream: $UPSTREAM_BASE_URL"

cleanup() {
  if [[ -n "${CCPROXY_PID:-}" ]]; then
    kill "$CCPROXY_PID" >/dev/null 2>&1 || true
    wait "$CCPROXY_PID" 2>/dev/null || true
  fi
}

trap cleanup EXIT INT TERM

uvx --from 'ccproxy-api[all]' ccproxy \
  --config "$CONFIG_FILE" \
  serve \
  --host "$UPSTREAM_HOST" \
  --port "$UPSTREAM_PORT" \
  --log-level WARNING &
CCPROXY_PID=$!

for _ in $(seq 1 30); do
  if curl -fsS "$UPSTREAM_BASE_URL/v1/models" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done

if ! curl -fsS "$UPSTREAM_BASE_URL/v1/models" >/dev/null 2>&1; then
  echo "ccproxy upstream did not become ready on $UPSTREAM_BASE_URL" >&2
  exit 1
fi

export CLAUDE_GATEWAY_UPSTREAM_BASE_URL="$UPSTREAM_BASE_URL"
export CLAUDE_GATEWAY_HOST="$LISTEN_HOST"
export CLAUDE_GATEWAY_PORT="$LISTEN_PORT"

uv run \
  --with fastapi \
  --with uvicorn \
  --with httpx \
  python "$ROOT_DIR/claude_gateway.py"
