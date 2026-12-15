#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC="$REPO_ROOT/macos-app/build/QuotaDeck.app"
DST="/Applications/QuotaDeck.app"

if [ "${1:-}" != "--no-build" ] || [ ! -d "$SRC" ]; then
  "$SCRIPT_DIR/build-macos-app.sh"
fi

pkill -x QuotaDeck 2>/dev/null || true
rm -rf "$DST"
cp -R "$SRC" "$DST"

# Register embedded WidgetKit extension with LaunchServices & PlugInKit.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DST" || true
pluginkit -a "$DST/Contents/PlugIns/QuotaDeckWidget.appex" 2>/dev/null || true

open -a "$DST"
echo "Installed and launched $DST"
