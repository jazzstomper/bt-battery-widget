#!/bin/sh
# BT Battery Widget — 自動起動を解除して常駐を止める。
LABEL="com.sei.btbatterywidget"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

launchctl unload "$PLIST" 2>/dev/null || true
rm -f "$PLIST"
pkill -f dualsense-widget 2>/dev/null || true

echo "✅ 自動起動を解除し、ウィジェットを終了しました。"
