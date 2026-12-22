import AppKit

/// Native-looking menu item view displaying a Bluetooth device's icon, name,
/// pin state, battery percentage, and a slim rounded progress bar.
final class DeviceMenuRowView: NSView {
    private let device: AccessoryBattery
    private let isPinnedInMenuBar: Bool
    private let isAutoSelected: Bool
    private let onClick: () -> Void

    private var trackingArea: NSTrackingArea?
    private var isHovered = false

    static let rowWidth: CGFloat = 292
    static let rowHeight: CGFloat = 46

    init(
        device: AccessoryBattery,
        isPinnedInMenuBar: Bool,
        isAutoSelected: Bool,
        onClick: @escaping () -> Void
    ) {
        self.device = device
        self.isPinnedInMenuBar = isPinnedInMenuBar
        self.isAutoSelected = isAutoSelected
        self.onClick = onClick
        super.init(frame: NSRect(x: 0, y: 0, width: Self.rowWidth, height: Self.rowHeight))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let existing = trackingArea {
            removeTrackingArea(existing)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard bounds.contains(point) else { return }
        onClick()
        enclosingMenuItem?.menu?.cancelTracking()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        let highlighted = isHovered || (enclosingMenuItem?.isHighlighted == true)

        if highlighted {
            let bgRect = bounds.insetBy(dx: 5, dy: 2)
            let bgPath = NSBezierPath(roundedRect: bgRect, xRadius: 5, yRadius: 5)
            NSColor.selectedContentBackgroundColor.setFill()
            bgPath.fill()
        }

        let primaryText: NSColor = highlighted ? .white : .labelColor
        let secondaryText: NSColor = highlighted ? NSColor.white.withAlphaComponent(0.8) : .secondaryLabelColor
        let barColor = batteryBarColor(highlighted: highlighted)

        // Left icon circle
        let iconBoxSize: CGFloat = 28
        let iconBoxRect = NSRect(x: 13, y: round((bounds.height - iconBoxSize) / 2.0), width: iconBoxSize, height: iconBoxSize)
        let circleBg: NSColor = highlighted
            ? NSColor.white.withAlphaComponent(0.20)
            : NSColor.labelColor.withAlphaComponent(0.07)
        circleBg.setFill()
        NSBezierPath(ovalIn: iconBoxRect).fill()

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        if let symbol = NSImage(systemSymbolName: device.kind.symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(symbolConfig) {
            let tinted = NSImage(size: symbol.size, flipped: false) { r in
                symbol.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
                primaryText.setFill()
                r.fill(using: .sourceAtop)
                return true
            }
            let drawRect = NSRect(
                x: iconBoxRect.midX - symbol.size.width / 2.0,
                y: iconBoxRect.midY - symbol.size.height / 2.0,
                width: symbol.size.width,
                height: symbol.size.height
            )
            tinted.draw(in: drawRect)
        }

        let contentLeft: CGFloat = iconBoxRect.maxX + 10
        let contentRight: CGFloat = bounds.width - 14

        // Right-aligned percentage text
        let pctFont = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        let pctColor: NSColor
        if highlighted {
            pctColor = .white
        } else if device.isLow {
            pctColor = .systemRed
        } else if device.isCharging {
            pctColor = .systemGreen
        } else {
            pctColor = .labelColor
        }
        let pctText = "\(device.percentage)%"
        let pctAttrs: [NSAttributedString.Key: Any] = [.font: pctFont, .foregroundColor: pctColor]
        let pctSize = (pctText as NSString).size(withAttributes: pctAttrs)
        let topRowY: CGFloat = bounds.height - 22
        (pctText as NSString).draw(at: NSPoint(x: contentRight - pctSize.width, y: topRowY), withAttributes: pctAttrs)

        // Charging bolt SF Symbol (crisp green / white when highlighted, instead of yellow emoji)
        var rightAccessoryWidth: CGFloat = pctSize.width
        if device.isCharging {
            let boltCfg = NSImage.SymbolConfiguration(pointSize: 10.5, weight: .semibold)
            if let bolt = NSImage(systemSymbolName: "bolt.fill", accessibilityDescription: nil)?
                .withSymbolConfiguration(boltCfg) {
                let boltColor: NSColor = highlighted ? .white : .systemGreen
                let tintedBolt = NSImage(size: bolt.size, flipped: false) { r in
                    bolt.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
                    boltColor.setFill()
                    r.fill(using: .sourceAtop)
                    return true
                }
                let boltX = contentRight - rightAccessoryWidth - 3 - bolt.size.width
                let boltY = topRowY + (pctSize.height - bolt.size.height) / 2.0
                tintedBolt.draw(in: NSRect(origin: NSPoint(x: boltX, y: boltY), size: bolt.size))
                rightAccessoryWidth += 3 + bolt.size.width
            }
        }

        // Pin badge right next to name if shown in menu bar
        let shownInBar = isPinnedInMenuBar || isAutoSelected
        if shownInBar {
            let pinConfig = NSImage.SymbolConfiguration(pointSize: 10, weight: .semibold)
            let pinName = isPinnedInMenuBar ? "pin.fill" : "checkmark"
            if let pinSymbol = NSImage(systemSymbolName: pinName, accessibilityDescription: nil)?
                .withSymbolConfiguration(pinConfig) {
                let pinColor: NSColor = highlighted ? .white : .controlAccentColor
                let tintedPin = NSImage(size: pinSymbol.size, flipped: false) { r in
                    pinSymbol.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1.0)
                    pinColor.setFill()
                    r.fill(using: .sourceAtop)
                    return true
                }
                let pinX = contentRight - rightAccessoryWidth - 6 - pinSymbol.size.width
                let pinY = topRowY + (pctSize.height - pinSymbol.size.height) / 2.0
                tintedPin.draw(in: NSRect(origin: NSPoint(x: pinX, y: pinY), size: pinSymbol.size))
                rightAccessoryWidth += 6 + pinSymbol.size.width
            }
        }

        // Device name (tail-truncated cleanly if long)
        let nameMaxWidth = max(40, contentRight - contentLeft - rightAccessoryWidth - 8)
        let nameStyle = NSMutableParagraphStyle()
        nameStyle.lineBreakMode = .byTruncatingTail
        let nameAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: primaryText,
            .paragraphStyle: nameStyle
        ]
        let nameRect = NSRect(x: contentLeft, y: topRowY, width: nameMaxWidth, height: 17)
        (device.name as NSString).draw(in: nameRect, withAttributes: nameAttrs)

        // Bottom row: slim battery bar + optional detail text (e.g. AirPods L/R or 充电中)
        let barY: CGFloat = 11
        let barHeight: CGFloat = 4.5
        let detailText = device.detailText
        var barWidth = contentRight - contentLeft

        if let detail = detailText {
            let detailAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10.5, weight: .regular),
                .foregroundColor: secondaryText
            ]
            let detailSize = (detail as NSString).size(withAttributes: detailAttrs)
            let detailX = contentRight - detailSize.width
            (detail as NSString).draw(at: NSPoint(x: detailX, y: barY - 4), withAttributes: detailAttrs)
            barWidth = max(48, detailX - contentLeft - 8)
        }

        let trackRect = NSRect(x: contentLeft, y: barY, width: barWidth, height: barHeight)
        let trackColor: NSColor = highlighted
            ? NSColor.white.withAlphaComponent(0.28)
            : NSColor.labelColor.withAlphaComponent(0.11)
        trackColor.setFill()
        NSBezierPath(roundedRect: trackRect, xRadius: barHeight / 2.0, yRadius: barHeight / 2.0).fill()

        let fillRatio = CGFloat(device.percentage) / 100.0
        let fillWidth = max(fillRatio > 0 ? barHeight : 0, barWidth * fillRatio)
        if fillWidth > 0 {
            let fillRect = NSRect(x: contentLeft, y: barY, width: fillWidth, height: barHeight)
            barColor.setFill()
            NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2.0, yRadius: barHeight / 2.0).fill()
        }
    }

    private func batteryBarColor(highlighted: Bool) -> NSColor {
        if highlighted {
            return .white
        }
        if device.isCharging {
            return .systemGreen
        }
        if device.isLow {
            return .systemRed
        }
        if device.percentage <= 40 {
            return .systemOrange
        }
        return .systemGreen
    }
}
