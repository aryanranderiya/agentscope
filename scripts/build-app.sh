#!/bin/sh
# Build AgentScope.app into build/: the release binary, its icons and Info.plist.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product AgentScope
APP=build/AgentScope.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AgentScope "$APP/Contents/MacOS/AgentScope"
# SwiftPM records the oldest supported macOS as the SDK, which makes macOS draw the app in that version's style.
BIN="$APP/Contents/MacOS/AgentScope"
vtool -set-build-version macos 15.0 "$(xcrun --show-sdk-version)" -replace -output "$BIN" "$BIN" 2>/dev/null
cp -R Resources/icons "$APP/Contents/Resources/icons"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>AgentScope</string>
  <key>CFBundleDisplayName</key><string>AgentScope</string>
  <key>CFBundleIdentifier</key><string>io.agentscope.app</string>
  <key>CFBundleExecutable</key><string>AgentScope</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
IDENTITY="${AGENTSCOPE_SIGN_IDENTITY:-Developer ID Application}"
codesign --force --sign "$IDENTITY" "$APP"
echo "built $APP"
