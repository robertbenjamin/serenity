#!/bin/sh
# Removes Serenity and its root guard: sudo Scripts/uninstall.sh
set -eu
if [ "$(id -u)" != 0 ] || [ -z "${SUDO_USER:-}" ]; then
  echo "Run: sudo Scripts/uninstall.sh" >&2
  exit 1
fi
root="/Library/Application Support/Serenity"
label=com.robertbenjamin.Serenity
if [ -f "$root/lock.json" ]; then
  echo "A locked session is running. Uninstall when it has ended." >&2
  exit 1
fi
launchctl bootout "gui/$(id -u "$SUDO_USER")/$label" 2>/dev/null || true
launchctl bootout "system/$label.guard" 2>/dev/null || true
rm -rf "$root" /Applications/Serenity.app /usr/local/bin/serenity-guard \
  "/Library/LaunchDaemons/$label.guard.plist" "/Library/LaunchAgents/$label.plist"
echo "Removed Serenity. Your lists stay in ~/Library/Application Support/Serenity."
