#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_FILE="$ROOT_DIR/launchd/com.local.codex-claude-proxy.plist.template"
LABEL="com.local.codex-claude-proxy"
TARGET_DIR="$HOME/Library/LaunchAgents"
TARGET_FILE="$TARGET_DIR/$LABEL.plist"
LOG_DIR="$ROOT_DIR/logs"
GUI_DOMAIN="gui/$(id -u)"
TMP_FILE="$(mktemp "$TARGET_DIR/$LABEL.XXXXXX.plist")"

build_launchd_path() {
  local -a candidates=(
    "$HOME/.local/bin"
    "/opt/homebrew/bin"
    "/opt/homebrew/sbin"
    "/usr/local/bin"
    "/usr/bin"
    "/bin"
    "/usr/sbin"
    "/sbin"
  )
  local bin
  for bin in uv uvx claude codex; do
    if command -v "$bin" >/dev/null 2>&1; then
      candidates+=("$(dirname "$(command -v "$bin")")")
    fi
  done

  local path_value=""
  local dir
  for dir in "${candidates[@]}"; do
    [[ -d "$dir" ]] || continue
    case ":$path_value:" in
      *":$dir:"*) ;;
      *)
        if [[ -n "$path_value" ]]; then
          path_value="${path_value}:$dir"
        else
          path_value="$dir"
        fi
        ;;
    esac
  done
  printf '%s\n' "$path_value"
}

PATH_VALUE="$(build_launchd_path)"

cleanup() {
  rm -f "$TMP_FILE"
}

trap cleanup EXIT

mkdir -p "$TARGET_DIR" "$LOG_DIR"

if [[ ! -f "$TEMPLATE_FILE" ]]; then
  echo "LaunchAgent template not found: $TEMPLATE_FILE" >&2
  exit 1
fi

sed \
  -e "s|__ROOT_DIR__|$ROOT_DIR|g" \
  -e "s|__LOG_DIR__|$LOG_DIR|g" \
  -e "s|__HOME__|$HOME|g" \
  -e "s|__PATH__|$PATH_VALUE|g" \
  "$TEMPLATE_FILE" >"$TMP_FILE"

mv "$TMP_FILE" "$TARGET_FILE"

if launchctl print "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1 || true
fi

launchctl bootstrap "$GUI_DOMAIN" "$TARGET_FILE"
launchctl enable "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1 || true
launchctl kickstart -k "$GUI_DOMAIN/$LABEL"

echo "Installed LaunchAgent: $TARGET_FILE"
echo "Status: launchctl print $GUI_DOMAIN/$LABEL"
echo "Logs: $LOG_DIR/launchd.stdout.log and $LOG_DIR/launchd.stderr.log"
