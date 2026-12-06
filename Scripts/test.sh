#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
. Scripts/sdk.sh
exec swift test $plugin_flags "$@"
