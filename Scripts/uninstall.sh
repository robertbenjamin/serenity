#!/bin/sh
# Removes Serenity and its root guard: sudo Scripts/uninstall.sh
set -eu
if [ "$(id -u)" != 0 ]; then
  echo "Run: sudo Scripts/uninstall.sh" >&2
  exit 1
fi
root="/Library/Application Support/Serenity"
label=com.robertbenjamin.Serenity
uid="$(id -u "${SUDO_USER:-$(stat -f %Su /dev/console)}")"
if [ -f "$root/lock.json" ]; then
  echo "A locked session is running. Uninstall when it has ended." >&2
  exit 1
fi
launchctl bootout "system/$label.guard" 2>/dev/null || true
rm -rf "$root" /Applications/Serenity.app /usr/local/bin/serenity-guard \
  "/Library/LaunchDaemons/$label.guard.plist" "/Library/LaunchAgents/$label.plist"
echo "Removed Serenity. Your lists stay in ~/Library/Application Support/Serenity."
# Last, because this stops the app, and the app may be what runs this script.
launchctl bootout "gui/$uid/$label" 2>/dev/null || true
