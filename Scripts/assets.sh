#!/bin/sh
# Compiles Assets/Assets.xcassets into the committed Assets/Assets.car. Run it after changing a colour.
# Needs Xcode: the Command Line Tools alone do not include actool.
set -eu
cd "$(dirname "$0")/.."
out="$(mktemp -d)"
xcrun actool Assets/Assets.xcassets --compile "$out" --platform macosx --minimum-deployment-target 26.0 \
  --accent-color AccentColor --output-partial-info-plist "$out/partial.plist" > /dev/null
cp "$out/Assets.car" Assets/
