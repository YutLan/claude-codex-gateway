#!/usr/bin/env bash

set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LABEL="com.local.codex-claude-proxy"
TARGET_FILE="$HOME/Library/LaunchAgents/$LABEL.plist"
GUI_DOMAIN="gui/$(id -u)"

echo "LaunchAgent file: $TARGET_FILE"
if [[ -f "$TARGET_FILE" ]]; then
  echo "LaunchAgent file exists: yes"
else
  echo "LaunchAgent file exists: no"
fi

echo
launchctl print "$GUI_DOMAIN/$LABEL" 2>/dev/null || echo "LaunchAgent is not currently loaded."

echo
echo "Recent stderr log:"
tail -n 20 "$ROOT_DIR/logs/launchd.stderr.log" 2>/dev/null || echo "No stderr log yet."
