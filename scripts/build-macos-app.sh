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

echo "[1/5] Generating Google Ceramic + Pixel LED Dial AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
ICON_GEN_SWIFT="$BUILD_DIR/generate_app_icon.swift"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"
cat > "$ICON_GEN_SWIFT" <<'SWIFT'
import AppKit
import Foundation

let outDir = CommandLine.arguments[1]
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
    let s = CGFloat(px)

    let inset = s * 0.085
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = CGPath(roundedRect: cardRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    // Pure Google ceramic-white squircle with subtle studio top-to-bottom light
    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()
    let tileColors = [
        CGColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1.0),
        CGColor(srgbRed: 0.941, green: 0.957, blue: 0.976, alpha: 1.0),
    ] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: tileColors, locations: [0, 1]) {
        ctx.drawLinearGradient(grad, start: CGPoint(x: s / 2, y: cardRect.maxY), end: CGPoint(x: s / 2, y: cardRect.minY), options: [])
    }
    ctx.restoreGState()

    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(srgbRed: 0.12, green: 0.13, blue: 0.16, alpha: 0.10))
    ctx.setLineWidth(max(1.0, s * 0.006))
    ctx.strokePath()

    let center = CGPoint(x: s / 2, y: s / 2)

    // Soft grounded shadow under the miniature 电子牌 disc
    ctx.saveGState()
    let shadowR = cardRect.width * 0.355
    ctx.setShadow(offset: CGSize(width: -s * 0.01, height: -s * 0.028), blur: s * 0.065, color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
    ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.17, blue: 0.19, alpha: 1.0))
    ctx.fillEllipse(in: CGRect(x: center.x - shadowR, y: center.y - shadowR, width: shadowR * 2, height: shadowR * 2))
    ctx.restoreGState()

    // Machined anodized dark-titanium bezel ring (matches live 电子牌 hardware puck)
    let bezelR = cardRect.width * 0.37
    let bezelRect = CGRect(x: center.x - bezelR, y: center.y - bezelR, width: bezelR * 2, height: bezelR * 2)
    ctx.saveGState()
    ctx.addEllipse(in: bezelRect)
    ctx.clip()
    let bezelCols = [
        CGColor(srgbRed: 0.32, green: 0.33, blue: 0.36, alpha: 1.0),
        CGColor(srgbRed: 0.13, green: 0.14, blue: 0.16, alpha: 1.0),
    ] as CFArray
    if let bGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bezelCols, locations: [0, 1]) {
        ctx.drawLinearGradient(bGrad, start: CGPoint(x: bezelRect.minX, y: bezelRect.maxY), end: CGPoint(x: bezelRect.maxX, y: bezelRect.minY), options: [])
    }
    ctx.restoreGState()

    ctx.addEllipse(in: bezelRect.insetBy(dx: max(0.5, s * 0.004), dy: max(0.5, s * 0.004)))
    ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.22))
    ctx.setLineWidth(max(0.8, s * 0.006))
    ctx.strokePath()

    // Obsidian circular LED disc
    let discR = cardRect.width * 0.315
    let discRect = CGRect(x: center.x - discR, y: center.y - discR, width: discR * 2, height: discR * 2)
    ctx.setFillColor(CGColor(srgbRed: 0.043, green: 0.047, blue: 0.058, alpha: 1.0))
    ctx.fillEllipse(in: discRect)

    // True pixel LED dot ring (28 crisp LED dots around the outer track + 16 inner dots)
    let outerDotCount = 28
    let outerRingR = discR * 0.77
    let dotR = max(0.8, discR * 0.072)
    for i in 0..<outerDotCount {
        let frac = CGFloat(i) / CGFloat(outerDotCount)
        let angle = CGFloat.pi / 2.0 - frac * CGFloat.pi * 2.0
        let dx = center.x + cos(angle) * outerRingR
        let dy = center.y + sin(angle) * outerRingR
        let lit = frac <= 0.76
        if lit {
            ctx.setFillColor(CGColor(srgbRed: 0.259, green: 0.522, blue: 0.957, alpha: 0.28))
            let hr = dotR * 1.45
            ctx.fillEllipse(in: CGRect(x: dx - hr, y: dy - hr, width: hr * 2, height: hr * 2))
            ctx.setFillColor(CGColor(srgbRed: 0.32, green: 0.59, blue: 1.0, alpha: 1.0))
            ctx.fillEllipse(in: CGRect(x: dx - dotR, y: dy - dotR, width: dotR * 2, height: dotR * 2))
            let cr = dotR * 0.48
            ctx.setFillColor(CGColor(srgbRed: 0.82, green: 0.92, blue: 1.0, alpha: 0.9))
            ctx.fillEllipse(in: CGRect(x: dx - cr, y: dy - cr, width: cr * 2, height: cr * 2))
        } else {
            ctx.setFillColor(CGColor(srgbRed: 0.16, green: 0.18, blue: 0.22, alpha: 1.0))
            ctx.fillEllipse(in: CGRect(x: dx - dotR, y: dy - dotR, width: dotR * 2, height: dotR * 2))
        }
    }

    // Inner precision 5h dot ring
    let innerDotCount = 18
    let innerRingR = discR * 0.50
    let innerDotR = max(0.6, discR * 0.045)
    for i in 0..<innerDotCount {
        let frac = CGFloat(i) / CGFloat(innerDotCount)
        let angle = CGFloat.pi / 2.0 - frac * CGFloat.pi * 2.0
        let dx = center.x + cos(angle) * innerRingR
        let dy = center.y + sin(angle) * innerRingR
        let lit = frac <= 0.85
        ctx.setFillColor(lit
            ? CGColor(srgbRed: 0.88, green: 0.91, blue: 0.96, alpha: 0.92)
            : CGColor(srgbRed: 0.15, green: 0.17, blue: 0.20, alpha: 0.8))
        ctx.fillEllipse(in: CGRect(x: dx - innerDotR, y: dy - innerDotR, width: innerDotR * 2, height: innerDotR * 2))
    }

    // Crisp 3x3 pixel LED center cluster
    let cell = discR * 0.12
    for gy in -1...1 {
        for gx in -1...1 {
            if abs(gx) == 1 && abs(gy) == 1 { continue }
            let cx = center.x + CGFloat(gx) * cell
            let cy = center.y + CGFloat(gy) * cell
            let r = cell * 0.36
            ctx.setFillColor(CGColor(srgbRed: 0.96, green: 0.98, blue: 1.0, alpha: 0.96))
            ctx.fillEllipse(in: CGRect(x: cx - r, y: cy - r, width: r * 2, height: r * 2))
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    let pngData = rep.representation(using: .png, properties: [:])!
    try pngData.write(to: URL(fileURLWithPath: outDir).appendingPathComponent(name))
}
SWIFT
xcrun swift -sdk "$SDK" "$ICON_GEN_SWIFT" "$ICONSET_DIR"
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
  echo "[4/5] No Apple Development certificate found; falling back to ad-hoc signing..."
  codesign --force --sign - --entitlements "$TMP_WIDGET_ENT" "$WIDGET_BUNDLE"
  codesign --force --sign - --entitlements "$TMP_APP_ENT" "$APP_BUNDLE"
fi

rm -f "$TMP_WIDGET_ENT" "$TMP_APP_ENT"

echo "[5/5] Verifying code signature..."
codesign --verify --deep --strict --verbose=2 "$APP_BUNDLE"

echo "Built and signed: $APP_BUNDLE (build $BUILD_NUMBER)"
