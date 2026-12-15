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

open "$APP_DST"

echo "Installed and launched $APP_DST"
