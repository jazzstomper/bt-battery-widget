#!/bin/sh
# BT Battery Widget — ビルドして、ログイン時に自動起動するよう登録する。
set -e

DIR="$(cd "$(dirname "$0")" && pwd)"
BIN="$DIR/dualsense-widget"
LABEL="com.sei.btbatterywidget"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

echo "▶ ビルド中…"
swiftc "$DIR/widget.swift" -o "$BIN"

echo "▶ LaunchAgent を作成: $PLIST"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>            <string>$LABEL</string>
    <key>ProgramArguments</key> <array><string>$BIN</string></array>
    <key>RunAtLoad</key>        <true/>
    <key>KeepAlive</key>        <false/>
</dict>
</plist>
EOF

echo "▶ 起動…"
launchctl unload "$PLIST" 2>/dev/null || true
launchctl load "$PLIST"

echo "✅ 完了。次回ログインからも自動で起動します。"
echo "   解除は ./uninstall.sh"
