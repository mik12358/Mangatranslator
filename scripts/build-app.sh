#!/bin/bash
# Builds build/Mangatranslator.app (Apple Silicon) and a zip of it.
# The app is signed ad hoc: the first time, open it with Control-click → Open.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.0}"
SHORT_VERSION="${VERSION%%-*}"        # 0.0.1-beta.1 -> 0.0.1
BUILD_NUMBER="${BUILD_NUMBER:-1}"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Mangatranslator"

APP="build/Mangatranslator.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Mangatranslator"
# The icon is drawn by scripts/make-icon.py; iconutil turns the PNGs into .icns.
iconutil -c icns assets/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>Mangatranslator</string>
    <key>CFBundleDisplayName</key><string>Mangatranslator</string>
    <key>CFBundleIdentifier</key><string>it.mspinolo.Mangatranslator</string>
    <key>CFBundleExecutable</key><string>Mangatranslator</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${SHORT_VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>MangatranslatorVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>27.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsLocalNetworking</key><true/>
        <key>NSAllowsArbitraryLoads</key><true/>
    </dict>
</dict>
</plist>
PLIST

codesign --force --deep --sign - "$APP"
(cd build && rm -f Mangatranslator.zip && ditto -c -k --keepParent Mangatranslator.app Mangatranslator.zip)
echo "Built $APP"
