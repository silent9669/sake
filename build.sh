#!/bin/sh
set -eu
cd "$(dirname "$0")"
APP="Sake.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
xcrun swiftc -O -swift-version 5 -parse-as-library \
    Sources/*.swift \
    -o "$APP/Contents/MacOS/Sake" \
    -framework SwiftUI -framework AppKit -framework Combine -framework Carbon -framework Charts -framework IOKit
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/WinMac/exit_game.rs "$APP/Contents/Resources/exit_game.rs"
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true
echo "Built $PWD/$APP"
