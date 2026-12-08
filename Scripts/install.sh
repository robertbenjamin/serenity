#!/bin/sh
# Installs Serenity and its root guard. bundle.sh --install runs this through sudo.
# Serenity.pkg runs the same script as its postinstall, with build/ next to it.
set -eu
cd "$(dirname "$0")"
[ -d build ] || cd ..
if [ "$(id -u)" != 0 ]; then
  echo "Run: Scripts/bundle.sh --install" >&2
  exit 1
fi
root="/Library/Application Support/Serenity"
label=com.robertbenjamin.Serenity
uid="$(id -u "${SUDO_USER:-$(stat -f %Su /dev/console)}")"
if [ -f "$root/lock.json" ]; then
  echo "A locked session is running. Install again when it has ended." >&2
  exit 1
fi

launchctl bootout "gui/$uid/$label" 2>/dev/null || true
launchctl bootout "system/$label.guard" 2>/dev/null || true
pkill -x Serenity || true

mkdir -p "$root" /usr/local/bin
rm -rf /Applications/Serenity.app "$root/yt-dlp"
ditto build/Serenity.app /Applications/Serenity.app
# A package stores extended attributes as ._ files, which would break the app's signature.
find /Applications/Serenity.app -name '._*' -delete
ditto -x -k /Applications/Serenity.app/Contents/Resources/yt-dlp_macos.zip "$root/yt-dlp"
install -m 755 build/serenity-guard "$root/serenity-guard"
ln -sf "$root/serenity-guard" /usr/local/bin/serenity-guard
# The guard only accepts connections from the app build with this code hash.
codesign -dvvv /Applications/Serenity.app 2>&1 | awk -F= '/^CDHash=/ { print $2 }' > "$root/app.cdhash"
chown -R root:wheel "$root" /Applications/Serenity.app
chmod 755 "$root"

cat > "/Library/LaunchDaemons/$label.guard.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$label.guard</string>
	<key>ProgramArguments</key>
	<array>
		<string>$root/serenity-guard</string>
	</array>
	<key>MachServices</key>
	<dict>
		<key>$label.guard</key>
		<true/>
	</dict>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>StandardOutPath</key>
	<string>/var/log/serenity-guard.log</string>
	<key>StandardErrorPath</key>
	<string>/var/log/serenity-guard.log</string>
</dict>
</plist>
PLIST
cat > "/Library/LaunchAgents/$label.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>$label</string>
	<key>ProgramArguments</key>
	<array>
		<string>/Applications/Serenity.app/Contents/MacOS/Serenity</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>LimitLoadToSessionType</key>
	<string>Aqua</string>
	<key>ProcessType</key>
	<string>Interactive</string>
</dict>
</plist>
PLIST

launchctl bootstrap system "/Library/LaunchDaemons/$label.guard.plist"
launchctl bootstrap "gui/$uid" "/Library/LaunchAgents/$label.plist"
echo "Installed Serenity and its guard."
