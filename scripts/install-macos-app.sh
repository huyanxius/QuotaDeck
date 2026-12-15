#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_SRC="$REPO_ROOT/macos-app/build/QuotaDeck.app"
APP_DST="/Applications/QuotaDeck.app"
LSREG="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"

"$SCRIPT_DIR/build-macos-app.sh"

# Stop both host app and stale WidgetKit extension process before replacing the bundle
pkill -x QuotaDeck 2>/dev/null || true
pkill -x QuotaDeckWidget 2>/dev/null || true
sleep 0.4

# Unregister build-dir copy so LaunchServices never confuses it with /Applications/QuotaDeck.app
"$LSREG" -u "$APP_SRC" >/dev/null 2>&1 || true

rm -rf "$APP_DST"
ditto "$APP_SRC" "$APP_DST"

"$LSREG" -f "$APP_DST" >/dev/null 2>&1 || true
pluginkit -a "$APP_DST/Contents/PlugIns/QuotaDeckWidget.appex" >/dev/null 2>&1 || true
pluginkit -e use -i dev.ianliu.quotadeck.widget >/dev/null 2>&1 || true

# Flush WidgetKit & Widget Gallery daemon caches so "编辑小组件" surfaces Quota Deck immediately
killall chronod NotificationCenter 2>/dev/null || true
sleep 1.2

# Launch via a user LaunchAgent (parented by launchd rather than a parent terminal/IDE process)
# so macOS 26 Tahoe attributes menu bar visibility directly to dev.ianliu.quotadeck.
LAUNCH_AGENT_DIR="$HOME/Library/LaunchAgents"
LAUNCH_AGENT_PLIST="$LAUNCH_AGENT_DIR/dev.ianliu.quotadeck.plist"
UID_NUM="$(id -u)"
mkdir -p "$LAUNCH_AGENT_DIR"
cat > "$LAUNCH_AGENT_PLIST" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>dev.ianliu.quotadeck</string>
  <key>ProgramArguments</key>
  <array>
    <string>/Applications/QuotaDeck.app/Contents/MacOS/QuotaDeck</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
</dict>
</plist>
PLIST

launchctl bootout "gui/$UID_NUM/dev.ianliu.quotadeck" 2>/dev/null || true
sleep 0.8
launchctl bootstrap "gui/$UID_NUM" "$LAUNCH_AGENT_PLIST"

echo "Installed and launched $APP_DST via LaunchAgent"
