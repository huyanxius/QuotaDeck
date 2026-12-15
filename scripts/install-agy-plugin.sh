#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SRC="$REPO_ROOT/agy-plugin"
DST="$HOME/.gemini/config/plugins/quota-deck"

mkdir -p "$DST"
rsync -a --delete \
  --exclude '.git' \
  --exclude 'node_modules' \
  --exclude 'sidecars/switcher/test' \
  --exclude 'sidecars/switcher/stage-src' \
  "$SRC/" "$DST/"

echo "Installed Quota Deck plugin to $DST"

# Restart only the quota-deck switcher sidecar (matched by cwd) so new routes in main.mjs take effect immediately.
for pid in $(pgrep -f "sidecar_sdk/register_loader.js main.mjs" || true); do
  cwd=$(lsof -a -p "$pid" -d cwd -Fn 2>/dev/null | sed -n 's/^n//p')
  if [ "$cwd" = "$DST/sidecars/switcher" ]; then
    kill -TERM "$pid" 2>/dev/null || true
    echo "Restarted quota-deck sidecar (old PID $pid)"
  fi
done
