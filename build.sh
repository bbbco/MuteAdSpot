#!/bin/bash
# Builds "Mute Ad Spot.app" into ./build. Pass --install to copy it to ~/Applications.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Mute Ad Spot"
APP="build/$APP_NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"

swiftc -O -swift-version 5 Sources/*.swift -o "$APP/Contents/MacOS/MuteAdSpot"

mkdir -p "$APP/Contents/Resources"
ICONSET="build/AppIcon.iconset"
rm -rf "$ICONSET"
swiftc -swift-version 5 Sources/Glyph.swift Tools/MakeIcon/main.swift -o build/make_icon
build/make_icon "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>MuteAdSpot</string>
    <key>CFBundleIdentifier</key><string>com.bgoad.MuteAdSpot</string>
    <key>CFBundleDisplayName</key><string>Mute Ad Spot</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleName</key><string>Mute Ad Spot</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSAppleEventsUsageDescription</key>
    <string>Reads Spotify's playback state and mutes it while an ad plays.</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"

if [[ "${1:-}" == "--install" ]]; then
    mkdir -p ~/Applications
    rm -rf ~/Applications/"$APP_NAME.app"
    cp -R "$APP" ~/Applications/
    echo "Installed to ~/Applications/$APP_NAME.app"
fi
echo "Built $APP"
