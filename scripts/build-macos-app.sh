#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$REPO_ROOT/macos-app"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/QuotaDeck.app"
WIDGET_BUNDLE="$APP_BUNDLE/Contents/PlugIns/QuotaDeckWidget.appex"

if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)

# Auto-detect the first Apple Development signing identity unless overridden via env.
SIGN_ID="${QUOTADECK_SIGN_ID:-}"
if [ -z "$SIGN_ID" ]; then
  SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1 || true)
fi

TEAM_ID="${QUOTADECK_TEAM_ID:-}"
if [ -z "$TEAM_ID" ] && [ -n "$SIGN_ID" ]; then
  CERT_PEM=$(security find-certificate -c "$SIGN_ID" -p 2>/dev/null || true)
  if [ -n "$CERT_PEM" ]; then
    TEAM_ID=$(printf '%s\n' "$CERT_PEM" | openssl x509 -noout -subject 2>/dev/null \
      | sed -n 's/.*OU=\([A-Z0-9]\{10\}\).*/\1/p' | head -n 1 || true)
  fi
fi

if [ -n "$TEAM_ID" ]; then
  APP_GROUP="${TEAM_ID}.dev.ianliu.quotadeck"
else
  APP_GROUP="dev.ianliu.quotadeck"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
mkdir -p "$WIDGET_BUNDLE/Contents/MacOS" "$WIDGET_BUNDLE/Contents/Resources"

echo "[1/4] Compiling QuotaDeckWidget.appex..."
xcrun swiftc \
  -O \
  -parse-as-library \
  -application-extension \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -target arm64-apple-macos14.0 \
  -sdk "$SDK" \
  -framework Foundation \
  -framework SwiftUI \
  -framework WidgetKit \
  -framework AppKit \
  "$ROOT/Shared/TelemetryModels.swift" \
  "$ROOT/Shared/AppGroupStore.swift" \
  "$ROOT/Shared/DesignTokens.swift" \
  "$ROOT/Widget/QuotaDeckWidget.swift" \
  -o "$WIDGET_BUNDLE/Contents/MacOS/QuotaDeckWidget"

sed \
  -e 's/$(EXECUTABLE_NAME)/QuotaDeckWidget/g' \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/dev.ianliu.quotadeck.widget/g' \
  -e 's/$(PRODUCT_NAME)/QuotaDeckWidget/g' \
  -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" \
  "$ROOT/Widget/Info.plist" > "$WIDGET_BUNDLE/Contents/Info.plist"

echo "[2/4] Compiling QuotaDeck.app..."
xcrun swiftc \
  -O \
  -parse-as-library \
  -target arm64-apple-macos14.0 \
  -sdk "$SDK" \
  -lsqlite3 \
  -framework Foundation \
  -framework SwiftUI \
  -framework WidgetKit \
  -framework AppKit \
  "$ROOT/Shared/TelemetryModels.swift" \
  "$ROOT/Shared/AppGroupStore.swift" \
  "$ROOT/Shared/DesignTokens.swift" \
  "$ROOT/Core/PricingEngine.swift" \
  "$ROOT/Core/AntigravityCollector.swift" \
  "$ROOT/Core/CodexCollector.swift" \
  "$ROOT/Core/ClaudeCollector.swift" \
  "$ROOT/Core/TelemetryCoordinator.swift" \
  "$ROOT/App/MenuBarDashboardView.swift" \
  "$ROOT/App/QuotaDeckApp.swift" \
  -o "$APP_BUNDLE/Contents/MacOS/QuotaDeck"

sed \
  -e 's/$(EXECUTABLE_NAME)/QuotaDeck/g' \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/dev.ianliu.quotadeck/g' \
  -e 's/$(PRODUCT_NAME)/QuotaDeck/g' \
  -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" \
  "$ROOT/App/Info.plist" > "$APP_BUNDLE/Contents/Info.plist"

TMP_WIDGET_ENT="$BUILD_DIR/widget.entitlements"
TMP_APP_ENT="$BUILD_DIR/app.entitlements"
sed -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" "$ROOT/Widget/QuotaDeckWidget.entitlements" > "$TMP_WIDGET_ENT"
sed -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" "$ROOT/App/QuotaDeck.entitlements" > "$TMP_APP_ENT"

if [ -n "$SIGN_ID" ]; then
  echo "[3/4] Code signing bundles with '$SIGN_ID' (App Group: $APP_GROUP)..."
  codesign --force --sign "$SIGN_ID" \
    --entitlements "$TMP_WIDGET_ENT" \
    --options runtime \
    "$WIDGET_BUNDLE"

  codesign --force --sign "$SIGN_ID" \
    --entitlements "$TMP_APP_ENT" \
    --options runtime \
    "$APP_BUNDLE"
else
  echo "[3/4] No Apple Development certificate found; falling back to ad-hoc signing..."
  codesign --force --sign - --entitlements "$TMP_WIDGET_ENT" "$WIDGET_BUNDLE"
  codesign --force --sign - --entitlements "$TMP_APP_ENT" "$APP_BUNDLE"
fi

rm -f "$TMP_WIDGET_ENT" "$TMP_APP_ENT"

echo "[4/4] Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "Built and signed: $APP_BUNDLE"
