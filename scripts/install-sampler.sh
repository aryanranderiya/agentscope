#!/bin/sh
# Install (or update) the read-only root sampler as a LaunchDaemon. Run with sudo.
# Usage: sudo scripts/install-sampler.sh <built binary> <client uid>
set -eu
BIN="$1"; CLIENT_UID="$2"
LABEL=io.agentscope.sampler
DEST=/Library/PrivilegedHelperTools/$LABEL
# Interactive: macOS starves Background jobs exactly when the Mac is overloaded, which is when this is needed.
PLIST=/Library/LaunchDaemons/$LABEL.plist
launchctl bootout system/$LABEL 2>/dev/null || true
install -o root -g wheel -m 755 "$BIN" "$DEST"
cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$DEST</string><string>--uid</string><string>$CLIENT_UID</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>StandardErrorPath</key><string>/var/log/$LABEL.log</string>
</dict></plist>
PL
chown root:wheel "$PLIST"; chmod 644 "$PLIST"
launchctl bootstrap system "$PLIST"
echo "installed $LABEL for uid $CLIENT_UID"
