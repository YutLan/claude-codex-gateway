#!/usr/bin/env bash

set -euo pipefail

LABEL="com.local.codex-claude-proxy"
TARGET_FILE="$HOME/Library/LaunchAgents/$LABEL.plist"
GUI_DOMAIN="gui/$(id -u)"

if launchctl print "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1; then
  launchctl bootout "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1 || true
fi

rm -f "$TARGET_FILE"

echo "Removed LaunchAgent: $TARGET_FILE"
