#!/bin/bash
# Assemble the SwiftPM binary into a .app (no Xcode here, so by hand).
# The bundle is needed for notifications and for the Bluetooth permission prompt.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="build/DeviceBar.app"
swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/DeviceBar "$APP/Contents/MacOS/DeviceBar"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>               <string>DeviceBar</string>
    <key>CFBundleIdentifier</key>         <string>dev.popring.devicebar</string>
    <key>CFBundleVersion</key>            <string>0.1.0</string>
    <key>CFBundleShortVersionString</key> <string>0.1.0</string>
    <key>CFBundleExecutable</key>         <string>DeviceBar</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>LSMinimumSystemVersion</key>     <string>13.0</string>
    <key>LSUIElement</key>                <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>读取已连接蓝牙鼠标、键盘的电量。</string>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
echo "Done: $APP  →  cp -R $APP ~/Applications/"
