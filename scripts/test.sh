#!/usr/bin/env bash
# Runs the unit tests with either Xcode or only the Command Line Tools.
set -euo pipefail

cd "$(dirname "$0")/.."

DEV_DIR="${DEVELOPER_DIR:-$(xcode-select -p)}"

if [[ "$DEV_DIR" != */CommandLineTools* ]]; then
    exec swift test "$@"
fi

# The Command Line Tools include Swift Testing, but some releases don't add it
# to SwiftPM's search paths.
FRAMEWORKS="$DEV_DIR/Library/Developer/Frameworks"
LIBRARIES="$DEV_DIR/Library/Developer/usr/lib"

if [[ ! -d "$FRAMEWORKS/Testing.framework" ]]; then
    echo "Error: Swift Testing was not found in $FRAMEWORKS." >&2
    echo "Update the Command Line Tools to run the tests. Building the app does not need it." >&2
    exit 1
fi

exec swift test \
    -Xswiftc -F -Xswiftc "$FRAMEWORKS" \
    -Xlinker -F -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$LIBRARIES" \
    "$@"
