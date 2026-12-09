#!/bin/bash
# Builds MahaBuddy and installs it to /Applications/MahaBuddy.app
#   BUNDLE_ID   bundle identifier   (default: app.mahabuddy.MahaBuddy)
#   SIGN_ID     codesign identity   (default: "-" = ad hoc; use a self-signed cert to keep macOS permissions across rebuilds)
#   INSTALL_DIR where to install    (default: /Applications)
set -euo pipefail
cd "$(dirname "$0")"
BUNDLE_ID="${BUNDLE_ID:-app.mahabuddy.MahaBuddy}"
SIGN_ID="${SIGN_ID:--}"
APP="${INSTALL_DIR:-/Applications}/MahaBuddy.app"
ARCH="${ARCH:-$(uname -m)}"; [ "$ARCH" = "arm64" ] || ARCH="x86_64"
VERSION="$(cat VERSION 2>/dev/null || echo 0.0.0)"

mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/en.lproj" "$APP/Contents/Resources/pt.lproj"
swiftc -O -swift-version 5 -target "$ARCH-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/MahaBuddy"
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>pt</string>
<key>CFBundleLocalizations</key><array><string>pt</string><string>en</string></array>
<key>CFBundleName</key><string>MahaBuddy</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
<key>CFBundleExecutable</key><string>MahaBuddy</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>NSMicrophoneUsageDescription</key><string>MahaBuddy uses the microphone for voice dictation.</string>
<key>NSAppleEventsUsageDescription</key><string>MahaBuddy controls Spotify (play, pause, playlists) when you use the Music panel.</string>
<key>NSSpeechRecognitionUsageDescription</key><string>MahaBuddy turns your speech into text for the quick ask.</string>
<key>NSServices</key><array><dict>
<key>NSMenuItem</key><dict><key>default</key><string>Perguntar ao Claude (MahaBuddy)</string></dict>
<key>NSMessage</key><string>askClaude</string>
<key>NSPortName</key><string>MahaBuddy</string>
<key>NSSendTypes</key><array><string>NSStringPboardType</string><string>public.utf8-plain-text</string></array>
</dict></array>
<key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
P
mkdir -p "$APP/Contents/Resources/pets"; cp pets/*.json "$APP/Contents/Resources/pets/"; mkdir -p "$APP/Contents/Resources/skills"; cp -R skills/* "$APP/Contents/Resources/skills/"
cp assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp i18n/en.strings "$APP/Contents/Resources/en.lproj/Localizable.strings"
: > "$APP/Contents/Resources/pt.lproj/Localizable.strings"
codesign --force --deep --sign "$SIGN_ID" --identifier "$BUNDLE_ID" "$APP"
echo "OK: $APP"
