#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="KeyBattery"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
INSTALL_PATH="/Applications/$APP_NAME.app"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

echo "==> Compiling Swift sources..."
swiftc -O \
  -framework AppKit \
  -framework IOKit \
  -framework ServiceManagement \
  "$ROOT_DIR/Sources/PowerMonitor.swift" \
  "$ROOT_DIR/Sources/MenuBarRenderer.swift" \
  "$ROOT_DIR/Sources/MenuViews.swift" \
  "$ROOT_DIR/Sources/AppDelegate.swift" \
  "$ROOT_DIR/Sources/main.swift" \
  -o "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"

echo "==> Generating AppIcon.icns..."
ICONSET_DIR="$BUILD_DIR/AppIcon.iconset"
rm -rf "$ICONSET_DIR"
mkdir -p "$ICONSET_DIR"

swift - "$ICONSET_DIR" <<'SWIFT'
import AppKit

let outDir = CommandLine.arguments[1]

func renderIcon(px: Int) -> Data {
    let size = NSSize(width: px, height: px)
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

    let bounds = NSRect(origin: .zero, size: size)
    let inset = CGFloat(px) * 0.08
    let cardRect = bounds.insetBy(dx: inset, dy: inset)
    let radius = cardRect.width * 0.225

    // Subtle dark gradient squircle
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    let gradient = NSGradient(
        starting: NSColor(calibratedRed: 0.17, green: 0.19, blue: 0.23, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.09, green: 0.10, blue: 0.13, alpha: 1.0)
    )!
    gradient.draw(in: bgPath, angle: -90)

    NSColor.white.withAlphaComponent(0.14).setStroke()
    bgPath.lineWidth = max(1, CGFloat(px) * 0.012)
    bgPath.stroke()

    // Keyboard symbol
    let symbolSize = CGFloat(px) * 0.36
    let cfg = NSImage.SymbolConfiguration(pointSize: symbolSize, weight: .medium)
    if let sym = NSImage(systemSymbolName: "keyboard", accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg) {
        let tinted = NSImage(size: sym.size, flipped: false) { r in
            sym.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
            NSColor.white.setFill()
            r.fill(using: .sourceAtop)
            return true
        }
        let drawRect = NSRect(
            x: (CGFloat(px) - sym.size.width) / 2.0,
            y: CGFloat(px) * 0.44 - sym.size.height / 2.0 + CGFloat(px) * 0.12,
            width: sym.size.width,
            height: sym.size.height
        )
        tinted.draw(in: drawRect)
    }

    // Glowing green battery bar at bottom
    let barW = cardRect.width * 0.56
    let barH = max(2, cardRect.height * 0.085)
    let barX = (CGFloat(px) - barW) / 2.0
    let barY = cardRect.minY + cardRect.height * 0.20
    let trackRect = NSRect(x: barX, y: barY, width: barW, height: barH)
    NSColor.white.withAlphaComponent(0.18).setFill()
    NSBezierPath(roundedRect: trackRect, xRadius: barH / 2, yRadius: barH / 2).fill()

    let fillRect = NSRect(x: barX, y: barY, width: barW * 0.84, height: barH)
    NSColor(calibratedRed: 0.22, green: 0.84, blue: 0.44, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: fillRect, xRadius: barH / 2, yRadius: barH / 2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(String, Int)] = [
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

for (name, px) in specs {
    let url = URL(fileURLWithPath: outDir).appendingPathComponent(name)
    try renderIcon(px: px).write(to: url)
}
SWIFT

iconutil -c icns "$ICONSET_DIR" -o "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET_DIR"

echo "==> Ad-hoc code signing..."
codesign --force --deep --sign - "$APP_BUNDLE"

if [[ "${1:-}" != "--no-install" ]]; then
  echo "==> Installing to $INSTALL_PATH..."
  pkill -x "$APP_NAME" 2>/dev/null || true
  rm -rf "$INSTALL_PATH"
  cp -R "$APP_BUNDLE" "$INSTALL_PATH"
  echo "==> Done: $INSTALL_PATH"
else
  echo "==> Built: $APP_BUNDLE"
fi
