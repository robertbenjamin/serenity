# Sourced by the other scripts. Without Xcode, the Command Line Tools lack the SwiftUI and
# Swift Testing macro plugins: build against the macOS 26 SDK and point at the testing plugin.
tools="$(xcode-select -p)"
plugin_flags=""
if [ -d "$tools/SDKs/MacOSX26.sdk" ]; then
  export SDKROOT="$tools/SDKs/MacOSX26.sdk"
  plugin_flags="-Xswiftc -plugin-path -Xswiftc $tools/usr/lib/swift/host/plugins/testing"
fi
