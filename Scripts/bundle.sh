#!/bin/sh
# Builds build/Serenity.app with yt-dlp inside. Pass --install to install it with its root guard (asks for sudo),
# or --pkg to build the installer build/Serenity.pkg.
set -eu
cd "$(dirname "$0")/.."
. Scripts/sdk.sh

swift build -c release
app=build/Serenity.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Serenity" "$app/Contents/MacOS/"
cp Scripts/Info.plist "$app/Contents/"
cp Assets/AppIcon.icns Assets/Assets.car Scripts/uninstall.sh "$app/Contents/Resources/"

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

cp "$(swift build -c release --show-bin-path)/SerenityGuard" build/serenity-guard
# The hardened runtime stops other processes from injecting code into the app.
codesign --force --options runtime --entitlements Scripts/Serenity.entitlements --sign - "$app"
echo "Built $app"
if [ "${1:-}" = "--install" ]; then
  sudo Scripts/install.sh
fi
if [ "${1:-}" = "--pkg" ]; then
  stage=build/pkg
  rm -rf "$stage"
  mkdir -p "$stage/build"
  cp Scripts/install.sh "$stage/postinstall"
  ditto "$app" "$stage/build/Serenity.app"
  cp build/serenity-guard "$stage/build/"
  version="$(plutil -extract CFBundleShortVersionString raw Scripts/Info.plist)"
  pkgbuild --nopayload --scripts "$stage" --identifier com.robertbenjamin.Serenity --version "$version" build/Serenity.pkg
  rm -rf "$stage"
fi
