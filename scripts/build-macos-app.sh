#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
ROOT="$REPO_ROOT/macos-app"
BUILD_DIR="$ROOT/build"
APP_BUNDLE="$BUILD_DIR/QuotaDeck.app"
WIDGET_BUNDLE="$APP_BUNDLE/Contents/PlugIns/QuotaDeckWidget.appex"
BUILD_NUMBER="${QUOTADECK_BUILD_NUMBER:-$(date +%Y%m%d%H%M)}"

if [ -d "/Applications/Xcode.app/Contents/Developer" ]; then
  export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
fi
SDK=$(xcrun --sdk macosx --show-sdk-path)

# Auto-detect the first Apple Development signing identity unless ad-hoc or explicit sign id is requested.
ADHOC_MODE="${QUOTADECK_ADHOC:-0}"
SIGN_ID="${QUOTADECK_SIGN_ID:-}"
if [ "$ADHOC_MODE" = "1" ] || [ "$SIGN_ID" = "-" ]; then
  SIGN_ID=""
  TEAM_ID=""
else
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
fi

if [ -n "$TEAM_ID" ]; then
  APP_GROUP="${TEAM_ID}.dev.ianliu.quotadeck"
else
  APP_GROUP="dev.ianliu.quotadeck"
fi

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
mkdir -p "$WIDGET_BUNDLE/Contents/MacOS" "$WIDGET_BUNDLE/Contents/Resources"

# Bundle OFL Google Sans TTF (converted from agy-plugin woff2 when fontTools is available).
WOFF2_SRC="$REPO_ROOT/agy-plugin/sidecars/switcher/public/fonts/GoogleSans-Latin.woff2"
if [ -f "$WOFF2_SRC" ] && command -v python3 >/dev/null 2>&1; then
  python3 - "$WOFF2_SRC" "$APP_BUNDLE/Contents/Resources/GoogleSans-Latin.ttf" "$WIDGET_BUNDLE/Contents/Resources/GoogleSans-Latin.ttf" <<'PY' 2>/dev/null || true
import shutil, sys
from fontTools.ttLib import TTFont
font = TTFont(sys.argv[1])
font.flavor = None
font.save(sys.argv[2])
shutil.copy2(sys.argv[2], sys.argv[3])
PY
fi

echo "[1/5] Generating sculpted matte 3D AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICON_GEN_SWIFT="$BUILD_DIR/generate_app_icon.swift"
ICON_SRC="$ROOT/Resources/AppIcon-1024.png"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
cat > "$ICON_GEN_SWIFT" <<'SWIFT'
import AppKit
import Foundation

let srcPath = CommandLine.arguments[1]
let outDir = CommandLine.arguments[2]
guard let srcImg = NSImage(contentsOfFile: srcPath),
      let srcCG = srcImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load source icon at \(srcPath)\n", stderr)
    exit(1)
}

let entries: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (name, px) in entries {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: px,
        pixelsHigh: px,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.interpolationQuality = .high
    let s = CGFloat(px)

    // Apple HIG macOS icon canvas: 824x824 squircle centered in 1024x1024 grid
    let inset = s * 0.0975
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.2237
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Subtle grounded macOS Dock drop shadow
    ctx.saveGState()
    ctx.setShadow(
        offset: CGSize(width: 0, height: -s * 0.018),
        blur: s * 0.038,
        color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.36)
    )
    ctx.addPath(cardPath)
    ctx.setFillColor(CGColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1.0))
    ctx.fillPath()
    ctx.restoreGState()

    // Draw sculpted matte 3D artwork clipped cleanly inside the macOS squircle
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    ctx.draw(srcCG, in: cardRect)
    ctx.restoreGState()

    // Whisper-thin architectural rim so the dark slate tile defines cleanly on dark wallpapers
    ctx.saveGState()
    let strokeW = max(0.75, s * 0.0045)
    let rimRect = cardRect.insetBy(dx: strokeW * 0.5, dy: strokeW * 0.5)
    let rimPath = CGPath(roundedRect: rimRect, cornerWidth: cornerRadius - strokeW * 0.5, cornerHeight: cornerRadius - strokeW * 0.5, transform: nil)
    ctx.addPath(rimPath)
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.setLineWidth(strokeW)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()
    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}
SWIFT
xcrun swift -sdk "$SDK" "$ICON_GEN_SWIFT" "$ICON_SRC" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR" "$ICON_GEN_SWIFT"

echo "[2/5] Compiling QuotaDeckWidget.appex (build $BUILD_NUMBER)..."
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
  -framework CoreText \
  "$ROOT/Shared/TelemetryModels.swift" \
  "$ROOT/Shared/AppGroupStore.swift" \
  "$ROOT/Shared/DesignTokens.swift" \
  "$ROOT/Shared/PixelLedDialView.swift" \
  "$ROOT/Widget/QuotaDeckWidget.swift" \
  -o "$WIDGET_BUNDLE/Contents/MacOS/QuotaDeckWidget"

sed \
  -e 's/$(EXECUTABLE_NAME)/QuotaDeckWidget/g' \
  -e 's/$(PRODUCT_BUNDLE_IDENTIFIER)/dev.ianliu.quotadeck.widget/g' \
  -e 's/$(PRODUCT_NAME)/QuotaDeckWidget/g' \
  -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" \
  -e "s|\$(QUOTADECK_BUILD_NUMBER)|$BUILD_NUMBER|g" \
  "$ROOT/Widget/Info.plist" > "$WIDGET_BUNDLE/Contents/Info.plist"

echo "[3/5] Compiling QuotaDeck.app..."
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
  -framework CoreText \
  "$ROOT/Shared/TelemetryModels.swift" \
  "$ROOT/Shared/AppGroupStore.swift" \
  "$ROOT/Shared/DesignTokens.swift" \
  "$ROOT/Shared/PixelLedDialView.swift" \
  "$ROOT/Core/PricingEngine.swift" \
  "$ROOT/Core/HistoryFileCache.swift" \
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
  -e "s|\$(QUOTADECK_BUILD_NUMBER)|$BUILD_NUMBER|g" \
  "$ROOT/App/Info.plist" > "$APP_BUNDLE/Contents/Info.plist"

TMP_WIDGET_ENT="$BUILD_DIR/widget.entitlements"
TMP_APP_ENT="$BUILD_DIR/app.entitlements"
sed -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" "$ROOT/Widget/QuotaDeckWidget.entitlements" > "$TMP_WIDGET_ENT"
sed -e "s|\$(QUOTADECK_APP_GROUP)|$APP_GROUP|g" "$ROOT/App/QuotaDeck.entitlements" > "$TMP_APP_ENT"

if [ -n "$SIGN_ID" ]; then
  echo "[4/5] Code signing bundles with '$SIGN_ID' (App Group: $APP_GROUP)..."
  codesign --force --sign "$SIGN_ID" \
    --entitlements "$TMP_WIDGET_ENT" \
    --options runtime \
    "$WIDGET_BUNDLE"

  codesign --force --sign "$SIGN_ID" \
    --entitlements "$TMP_APP_ENT" \
    --options runtime \
    "$APP_BUNDLE"
else
  echo "[4/5] Ad-hoc signing bundles (App Group: $APP_GROUP)..."
  codesign --force --sign - --entitlements "$TMP_WIDGET_ENT" "$WIDGET_BUNDLE"
  codesign --force --sign - --entitlements "$TMP_APP_ENT" "$APP_BUNDLE"
fi

rm -f "$TMP_WIDGET_ENT" "$TMP_APP_ENT"

echo "[5/5] Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "Built and signed: $APP_BUNDLE (build $BUILD_NUMBER)"
