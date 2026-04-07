#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEFAULT_CLAUDE_WORKDIR="${PWD}"

main() {
  export ANTHROPIC_BASE_URL="${ANTHROPIC_BASE_URL:-http://127.0.0.1:8765/codex}"
  export ANTHROPIC_AUTH_TOKEN="${ANTHROPIC_AUTH_TOKEN:-codex-local-proxy}"
  export ANTHROPIC_API_KEY="${ANTHROPIC_API_KEY:-$ANTHROPIC_AUTH_TOKEN}"

  # Map Claude Code's built-in aliases onto Codex models.
  export ANTHROPIC_DEFAULT_OPUS_MODEL="${ANTHROPIC_DEFAULT_OPUS_MODEL:-gpt-5.4}"
  export ANTHROPIC_DEFAULT_SONNET_MODEL="${ANTHROPIC_DEFAULT_SONNET_MODEL:-gpt-5.3-codex}"
  export ANTHROPIC_DEFAULT_HAIKU_MODEL="${ANTHROPIC_DEFAULT_HAIKU_MODEL:-gpt-5.2-codex}"

  # Make the model picker labels less confusing when routed through the proxy.
  export ANTHROPIC_DEFAULT_OPUS_MODEL_NAME="${ANTHROPIC_DEFAULT_OPUS_MODEL_NAME:-GPT-5.4}"
  export ANTHROPIC_DEFAULT_SONNET_MODEL_NAME="${ANTHROPIC_DEFAULT_SONNET_MODEL_NAME:-GPT-5.3 Codex}"
  export ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME="${ANTHROPIC_DEFAULT_HAIKU_MODEL_NAME:-GPT-5.2 Codex}"

  if ! command -v claude >/dev/null 2>&1; then
    echo "claude not found. Install Claude Code first: curl -fsSL https://claude.ai/install.sh | bash" >&2
    return 1
  fi

  if [[ -t 2 ]]; then
    echo "ANTHROPIC_BASE_URL=$ANTHROPIC_BASE_URL" >&2
    echo "ANTHROPIC_DEFAULT_SONNET_MODEL=$ANTHROPIC_DEFAULT_SONNET_MODEL" >&2
    echo "ANTHROPIC_DEFAULT_HAIKU_MODEL=$ANTHROPIC_DEFAULT_HAIKU_MODEL" >&2
  fi

  if ! curl -fsS "$ANTHROPIC_BASE_URL/v1/models" >/dev/null 2>&1; then
    echo "Warning: proxy is not reachable at $ANTHROPIC_BASE_URL" >&2
    echo "Start it first with ./run-ccproxy.sh if Claude Code cannot connect." >&2
  fi

  if [[ "${BASH_SOURCE[0]}" != "$0" ]]; then
    return 0
  fi

  local claude_workdir
  claude_workdir="${CLAUDE_WORKDIR:-$DEFAULT_CLAUDE_WORKDIR}"
  if [[ -d "$claude_workdir" ]]; then
    cd "$claude_workdir"
  fi

  exec claude "$@"
}

main "$@"
