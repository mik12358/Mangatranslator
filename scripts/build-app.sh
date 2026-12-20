#!/bin/bash
# Builds build/MangaTraduci.app (Apple Silicon) and a zip of it.
# The app is signed ad hoc: the first time, open it with right click → Open.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.0.1}"
swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/MangaTraduci"

APP="build/MangaTraduci.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/MangaTraduci"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>MangaTraduci</string>
    <key>CFBundleDisplayName</key><string>MangaTraduci</string>
    <key>CFBundleIdentifier</key><string>it.mspinolo.MangaTraduci</string>
    <key>CFBundleExecutable</key><string>MangaTraduci</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${VERSION}</string>
    <key>CFBundleVersion</key><string>${VERSION}</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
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
(cd build && rm -f MangaTraduci.zip && ditto -c -k --keepParent MangaTraduci.app MangaTraduci.zip)
echo "Pronto: $APP"
