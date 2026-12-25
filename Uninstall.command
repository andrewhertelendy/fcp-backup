#!/bin/bash
# Removes FCP Backup. Existing backups are not touched. Run: bash Uninstall.command
set -u
PLUGIN="${HOME:?}/Library/Application Support/CommandPost/Plugins/fcp-backup"

rm -f "${PLUGIN:?}/init.lua" "${PLUGIN:?}/backup.sh" "${PLUGIN:?}/migrated-destination.txt"
rmdir "$PLUGIN" 2>/dev/null
rm -rf "${HOME:?}/Library/Application Support/FCP Backup"

if osascript -e 'application "CommandPost" is running' 2>/dev/null | grep -q true; then
  osascript -e 'tell application "CommandPost" to quit' >/dev/null 2>&1
  sleep 3
  open -a CommandPost
fi
echo "FCP Backup was removed. Your existing backups were not deleted."
