#!/bin/bash
# Builds SnipIt and assembles build/SnipIt.app.
set -euo pipefail
cd "$(dirname "$0")/.."

# The filter hides a harmless linker warning that the Command Line Tools print without
# Xcode. With pipefail, a failed build still stops the script here.
swift build -c release 2>&1 | { grep -v "ld: warning: search path" || true; }
BINARY="$(swift build -c release --show-bin-path)/SnipIt"

APP="build/SnipIt.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/SnipIt"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

# Ad-hoc signature: enough to run on this Mac. Because the signature changes with every
# build, macOS asks for Screen Recording permission again after each rebuild.
codesign --force --sign - "$APP"
echo "Built $APP"
