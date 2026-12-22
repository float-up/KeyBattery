#!/usr/bin/env bash
set -euo pipefail

pkill -x KeyBattery 2>/dev/null || true
rm -rf /Applications/KeyBattery.app
rm -f "$HOME/Library/LaunchAgents/com.local.KeyBattery.plist"
defaults delete com.local.KeyBattery 2>/dev/null || true
echo "KeyBattery uninstalled cleanly."
