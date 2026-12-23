#!/bin/sh
# Build AgentScope.app into build/: the release binary, the built UI and Info.plist.
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product AgentScope
(cd ui && pnpm build)
APP=build/AgentScope.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/AgentScope "$APP/Contents/MacOS/AgentScope"
cp -R ui/dist "$APP/Contents/Resources/ui"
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
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PL
# A stable identity keeps the Screen Recording permission across rebuilds.
IDENTITY="${AGENTSCOPE_SIGN_IDENTITY:-Developer ID Application}"
codesign --force --sign "$IDENTITY" "$APP"
echo "built $APP"
