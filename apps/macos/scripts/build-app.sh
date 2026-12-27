#!/bin/sh
# Builds build/Aside.app. With --install, also copies it to /Applications.
set -eu
cd "$(dirname "$0")/.."

swift build -c release
app=build/Aside.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Aside" "$app/Contents/MacOS/Aside"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# Signed for this Mac only. Sharing the app needs an Apple Developer ID.
codesign --force --sign - "$app"
echo "Built $PWD/$app"

if [ "${1:-}" = "--install" ]; then
    rm -rf /Applications/Aside.app
    cp -R "$app" /Applications/Aside.app
    echo "Installed /Applications/Aside.app"
fi
