#!/bin/sh
# Builds build/Serenity.app with yt-dlp inside. Pass --install to copy it to /Applications.
set -eu
cd "$(dirname "$0")/.."
. Scripts/sdk.sh

swift build -c release
app=build/Serenity.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Serenity" "$app/Contents/MacOS/"
cp Scripts/Info.plist "$app/Contents/"
cp Assets/AppIcon.icns "$app/Contents/Resources/"

release=https://github.com/yt-dlp/yt-dlp/releases/latest/download
zip=build/yt-dlp_macos.zip
if [ ! -f "$zip" ]; then
  curl -fsSL -o "$zip.part" "$release/yt-dlp_macos.zip"
  expected="$(curl -fsSL "$release/SHA2-256SUMS" | awk '$2 == "yt-dlp_macos.zip" { print $1 }')"
  actual="$(shasum -a 256 "$zip.part" | cut -d ' ' -f 1)"
  if [ -z "$expected" ] || [ "$expected" != "$actual" ]; then
    echo "yt-dlp checksum mismatch" >&2
    exit 1
  fi
  mv "$zip.part" "$zip"
fi
cp "$zip" "$app/Contents/Resources/"

codesign --force --sign - "$app"
if [ "${1:-}" = "--install" ]; then
  rm -rf /Applications/Serenity.app
  cp -R "$app" /Applications/
fi
echo "Built $app"
