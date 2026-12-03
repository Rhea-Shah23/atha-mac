#!/bin/zsh
# Builds the Step 0 spike as AthaSpike.app (com.atha.mac.spike). Needs its own Accessibility grant.
set -euo pipefail
cd "$(dirname "$0")"
APP=build/AthaSpike.app
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
swiftc -O -swift-version 5 main.swift -o "$APP/Contents/MacOS/Atha"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.atha.mac.spike</string>
<key>CFBundleName</key><string>Atha</string>
<key>CFBundleExecutable</key><string>Atha</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
ID=$(security find-identity -v -p codesigning | grep -m1 -E '"Apple Development|"Developer ID' | awk '{print $2}' || true)
codesign --force --sign "${ID:--}" --identifier com.atha.mac.spike "$APP"
codesign -dv "$APP" 2>&1 | grep -E 'Identifier|Authority=Apple Dev|TeamIdentifier'
