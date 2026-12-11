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

# Signed with the "SnipIt Signing" certificate if this Mac's keychain has one, so that the
# app keeps the same identity from build to build and macOS keeps its Screen Recording
# permission. Otherwise ad-hoc, which is enough to run but changes with every build.
if codesign --force --sign "SnipIt Signing" "$APP" 2>/dev/null; then
    echo "Signed with the SnipIt Signing certificate"
else
    codesign --force --sign - "$APP"
    echo "Signed ad-hoc (no SnipIt Signing certificate on this Mac)"
fi
echo "Built $APP"
