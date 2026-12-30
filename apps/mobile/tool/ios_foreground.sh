#!/bin/sh
set -eu

# SwiftPM reads the environment at resolution. Xcode may reuse an older value.
config="$(CDPATH= cd "$(dirname "$0")/../ios/Flutter" && pwd)/ForegroundLocation.xcconfig"
if [ ! -r "$config" ] || [ "${XCODE_XCCONFIG_FILE:-$config}" != "$config" ]; then
  echo "Missing foreground location config or conflicting XCODE_XCCONFIG_FILE." >&2
  exit 1
fi
export BYPASS_PERMISSION_LOCATION_ALWAYS=1
export XCODE_XCCONFIG_FILE="$config"

# Use the same settings for isolated native builds and regular Flutter commands.
if [ "${1:-}" = xcodebuild ]; then
  exec "$@"
fi
exec flutter "$@"
