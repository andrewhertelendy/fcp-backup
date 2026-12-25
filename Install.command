#!/bin/bash
# Installs or updates FCP Backup. Run: bash Install.command
set -u
cd "$(dirname "$0")" || exit 1

PLUGINS="${HOME:?}/Library/Application Support/CommandPost/Plugins"
NEW="$PLUGINS/fcp-backup"
OLD="$PLUGINS/fcp-mentes"   # name before version 1.0

if [ ! -d /Applications/CommandPost.app ] && [ ! -d "$HOME/Applications/CommandPost.app" ]; then
  echo "CommandPost is required, but it was not found in Applications."
  echo "Get it from https://commandpost.fcp.cafe, open it once, then run this installer again."
  exit 1
fi

mkdir -p "$NEW" "$HOME/Library/Logs" || exit 1
touch "$HOME/Library/Logs/fcp-backup.log"
cp plugin/fcp-backup/init.lua plugin/fcp-backup/backup.sh "$NEW/" || { echo "Installation failed."; exit 1; }

if [ -d "$OLD" ]; then
  [ -f "$OLD/alap-celmappa.txt" ] && cp "$OLD/alap-celmappa.txt" "$NEW/migrated-destination.txt"
  rm -f "${OLD:?}/init.lua" "${OLD:?}/fcp-mentes.sh" "${OLD:?}/alap-celmappa.txt"
  rmdir "$OLD" 2>/dev/null
  echo "The previous version was replaced. Your settings and backups are kept."
fi
launchctl bootout "gui/$(id -u)/local.fcp-mentes" 2>/dev/null
rm -f "$HOME/Library/LaunchAgents/local.fcp-mentes.plist"

osascript -e 'if application "CommandPost" is running then tell application "CommandPost" to quit' >/dev/null 2>&1
sleep 3
open -a CommandPost

echo
echo "FCP Backup is installed."
echo "Open Final Cut Pro: an \"FCP\" menu appears in the menu bar, where you can choose the destination."
echo "CommandPost must be running for backups to happen. Turn on its launch at startup setting."
