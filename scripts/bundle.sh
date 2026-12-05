#!/bin/bash
# Assemble the SwiftPM binary into a .app (no Xcode needed, so it's done by hand),
# plus a zip for GitHub Releases. The bundle is required for notifications and
# for the Bluetooth permission prompt.
#   ./scripts/bundle.sh            → build/DeviceBar.app + build/DeviceBar-v<version>-macos.zip
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="0.2.1"
APP="build/DeviceBar.app"

# Universal (Apple silicon + Intel). Multi-arch builds land in .build/out instead of .build/release.
swift build -c release --arch arm64 --arch x86_64
BIN=".build/out/Products/Release/DeviceBar"

rm -rf build
mkdir -p "$APP/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DeviceBar"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>               <string>DeviceBar</string>
    <key>CFBundleIdentifier</key>         <string>dev.popring.devicebar</string>
    <key>CFBundleVersion</key>            <string>$VERSION</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleExecutable</key>         <string>DeviceBar</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>LSMinimumSystemVersion</key>     <string>13.0</string>
    <!-- Menu bar app: no Dock icon, no Cmd-Tab entry -->
    <key>LSUIElement</key>                <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>DeviceBar reads the battery level of your connected Bluetooth devices.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: not notarized, so downloaded copies need one "Open Anyway" (see README).
codesign --force --deep --sign - "$APP"
(cd build && ditto -c -k --keepParent DeviceBar.app "DeviceBar-v$VERSION-macos.zip")
echo "Done: $APP and build/DeviceBar-v$VERSION-macos.zip"
