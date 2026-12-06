#!/bin/bash
# Assemble the SwiftPM binary into a .app (no Xcode needed, so it's done by hand),
# plus a zip for GitHub Releases. The bundle is required for notifications and
# for the Bluetooth permission prompt.
#   ./scripts/bundle.sh            → build/SoundStay.app + build/SoundStay-v<version>-macos.zip
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="0.3.0"
APP="build/SoundStay.app"

# Universal (Apple silicon + Intel). Multi-arch builds land in .build/out instead of .build/release.
swift build -c release --arch arm64 --arch x86_64
BIN=".build/out/Products/Release/SoundStay"

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SoundStay"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>               <string>SoundStay</string>
    <key>CFBundleIdentifier</key>         <string>dev.popring.soundstay</string>
    <key>CFBundleVersion</key>            <string>$VERSION</string>
    <key>CFBundleShortVersionString</key> <string>$VERSION</string>
    <key>CFBundleExecutable</key>         <string>SoundStay</string>
    <key>CFBundleIconFile</key>           <string>AppIcon</string>
    <key>CFBundlePackageType</key>        <string>APPL</string>
    <key>LSMinimumSystemVersion</key>     <string>13.0</string>
    <!-- Menu bar app: no Dock icon, no Cmd-Tab entry -->
    <key>LSUIElement</key>                <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>SoundStay reads the battery level of your connected Bluetooth devices.</string>
</dict>
</plist>
PLIST

# Ad-hoc signature: not notarized, so downloaded copies need one "Open Anyway" (see README).
codesign --force --deep --sign - "$APP"
(cd build && ditto -c -k --keepParent SoundStay.app "SoundStay-v$VERSION-macos.zip")
echo "Done: $APP and build/SoundStay-v$VERSION-macos.zip"
