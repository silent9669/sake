#!/bin/sh
set -eu
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Info.plist)
STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
ditto Sake.app "$STAGE/Sake.app"
ln -s /Applications "$STAGE/Applications"
cp "Resources/First Launch.txt" "$STAGE/First Launch.txt"
mkdir -p dist
rm -f "dist/Sake-$VERSION.dmg" "dist/Sake-$VERSION.zip"
hdiutil create -volname "Sake" -srcfolder "$STAGE" -ov -format UDZO "dist/Sake-$VERSION.dmg" >/dev/null
ditto -c -k --sequesterRsrc --keepParent Sake.app "dist/Sake-$VERSION.zip"
echo "Packaged dist/Sake-$VERSION.dmg and dist/Sake-$VERSION.zip"
