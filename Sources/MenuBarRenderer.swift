import AppKit

enum MenuBarStyle: String, CaseIterable {
    case iconPercent
    case iconBatteryPercent
    case percentOnly

    var title: String {
        switch self {
        case .iconPercent: return "图标 + 百分比"
        case .iconBatteryPercent: return "图标 + 电池 + 百分比"
        case .percentOnly: return "仅百分比"
        }
    }
}

struct MenuBarRenderer {
    static func render(
        devices: [AccessoryBattery],
        style: MenuBarStyle,
        colorful: Bool,
        appearance: NSAppearance
    ) -> NSImage {
        if devices.isEmpty {
            return renderDisconnected(appearance: appearance)
        }

        let needsColor = colorful || devices.contains(where: { $0.isCharging || $0.isLow || $0.percentage <= 40 })
        let segments = devices.map { device in
            measureSegment(device: device, style: style)
        }

        let segmentGap: CGFloat = 9
        let sidePadding: CGFloat = 2
        let totalWidth = segments.reduce(CGFloat(0)) { $0 + $1.width }
            + CGFloat(max(0, segments.count - 1)) * segmentGap
            + sidePadding * 2
        let height: CGFloat = 22

        let image = NSImage(size: NSSize(width: ceil(totalWidth), height: height), flipped: false) { _ in
            appearance.performAsCurrentDrawingAppearance {
                var x = sidePadding
                for (index, device) in devices.enumerated() {
                    let seg = segments[index]
                    drawSegment(
                        device: device,
                        style: style,
                        colorful: colorful,
                        useTemplate: !needsColor,
                        isDark: appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua,
                        originX: x,
                        height: height,
                        measured: seg
                    )
                    x += seg.width + segmentGap
                }
            }
            return true
        }
        image.isTemplate = !needsColor
        return image
    }

    private struct SegmentMetrics {
        let iconImage: NSImage?
        let iconSize: NSSize
        let batteryWidth: CGFloat
        let text: String
        let textFont: NSFont
        let textSize: NSSize
        let boltImage: NSImage?
        let boltSize: NSSize
        let width: CGFloat
    }

    private static let textFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    private static let iconGap: CGFloat = 4
    private static let batteryGap: CGFloat = 3.5
    private static let batteryBodyWidth: CGFloat = 17.5
    private static let batteryCapWidth: CGFloat = 1.8
    private static let batteryTotalWidth: CGFloat = batteryBodyWidth + 1.0 + batteryCapWidth

    private static func makeSymbol(name: String, pointSize: CGFloat, weight: NSFont.Weight) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }

    private static func measureSegment(device: AccessoryBattery, style: MenuBarStyle) -> SegmentMetrics {
        let text = "\(device.percentage)%"
        let textSize = (text as NSString).size(withAttributes: [.font: textFont])

        var iconImage: NSImage?
        var iconSize = NSSize.zero
        if style != .percentOnly {
            let pointSize: CGFloat = (style == .iconBatteryPercent) ? 12.5 : 13.5
            iconImage = makeSymbol(name: device.kind.symbolName, pointSize: pointSize, weight: .medium)
            if let img = iconImage {
                iconSize = img.size
            }
        }

        let batteryWidth: CGFloat = (style == .iconBatteryPercent) ? batteryTotalWidth : 0

        var boltImage: NSImage?
        var boltSize = NSSize.zero
        if device.isCharging {
            boltImage = makeSymbol(name: "bolt.fill", pointSize: 9.5, weight: .semibold)
            if let bolt = boltImage {
                boltSize = bolt.size
            }
        }

        var width: CGFloat = 0
        if iconSize.width > 0 {
            width += iconSize.width + iconGap
        }
        if batteryWidth > 0 {
            width += batteryWidth + batteryGap
        }
        width += ceil(textSize.width)
        if boltSize.width > 0 {
            width += 2 + boltSize.width
        }

        return SegmentMetrics(
            iconImage: iconImage,
            iconSize: iconSize,
            batteryWidth: batteryWidth,
            text: text,
            textFont: textFont,
            textSize: textSize,
            boltImage: boltImage,
            boltSize: boltSize,
            width: width
        )
    }

    private static func accentColor(for device: AccessoryBattery, colorful: Bool) -> NSColor? {
        if device.isCharging {
            return NSColor.systemGreen
        }
        if device.isLow {
            return NSColor.systemRed
        }
        if device.percentage <= 40 {
            return NSColor.systemOrange
        }
        return colorful ? NSColor.systemGreen : nil
    }

    private static func drawTintedSymbol(_ symbol: NSImage, in rect: NSRect, color: NSColor) {
        let tinted = NSImage(size: symbol.size, flipped: false) { bounds in
            symbol.draw(in: bounds, from: .zero, operation: .sourceOver, fraction: 1.0)
            color.setFill()
            bounds.fill(using: .sourceAtop)
            return true
        }
        tinted.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    private static func drawSegment(
        device: AccessoryBattery,
        style: MenuBarStyle,
        colorful: Bool,
        useTemplate: Bool,
        isDark: Bool,
        originX: CGFloat,
        height: CGFloat,
        measured: SegmentMetrics
    ) {
        let baseColor: NSColor
        if useTemplate {
            baseColor = .black
        } else {
            baseColor = isDark ? .white : NSColor.black.withAlphaComponent(0.85)
        }
        let emphasis = accentColor(for: device, colorful: colorful)

        // Default mode (!colorful): keep icons and battery outline monochrome, only tint the percentage text
        // (>40% monochrome, 21%-40% orange, <=20% red, charging green).
        // Colorful mode (colorful): tint icons/battery fill as well across all tiers.
        let iconColor: NSColor
        let textColor: NSColor
        let batteryFillColor: NSColor
        let batteryStrokeColor: NSColor

        if useTemplate {
            iconColor = baseColor
            textColor = baseColor
            batteryFillColor = baseColor
            batteryStrokeColor = baseColor.withAlphaComponent(0.75)
        } else if !colorful {
            iconColor = baseColor
            textColor = emphasis ?? baseColor
            batteryFillColor = baseColor
            batteryStrokeColor = baseColor.withAlphaComponent(0.75)
        } else if device.isLow {
            iconColor = .systemRed
            textColor = .systemRed
            batteryFillColor = .systemRed
            batteryStrokeColor = NSColor.systemRed.withAlphaComponent(0.85)
        } else if style == .iconBatteryPercent {
            iconColor = baseColor
            textColor = baseColor
            batteryFillColor = emphasis ?? baseColor
            batteryStrokeColor = baseColor.withAlphaComponent(0.75)
        } else {
            iconColor = emphasis ?? baseColor
            textColor = emphasis ?? baseColor
            batteryFillColor = emphasis ?? baseColor
            batteryStrokeColor = baseColor.withAlphaComponent(0.75)
        }

        var x = originX

        if let icon = measured.iconImage {
            let y = round((height - measured.iconSize.height) / 2.0)
            let rect = NSRect(origin: NSPoint(x: x, y: y), size: measured.iconSize)
            drawTintedSymbol(icon, in: rect, color: iconColor)
            x += measured.iconSize.width + iconGap
        }

        if measured.batteryWidth > 0 {
            drawMiniBattery(
                x: x,
                height: height,
                percentage: device.percentage,
                strokeColor: batteryStrokeColor,
                fillColor: batteryFillColor
            )
            x += measured.batteryWidth + batteryGap
        }

        let textY = floor((height - measured.textSize.height) / 2.0) + 0.5
        let attrs: [NSAttributedString.Key: Any] = [
            .font: measured.textFont,
            .foregroundColor: textColor
        ]
        (measured.text as NSString).draw(at: NSPoint(x: x, y: textY), withAttributes: attrs)
        x += ceil(measured.textSize.width)

        if let bolt = measured.boltImage {
            x += 2
            let y = round((height - measured.boltSize.height) / 2.0)
            let rect = NSRect(origin: NSPoint(x: x, y: y), size: measured.boltSize)
            drawTintedSymbol(bolt, in: rect, color: useTemplate ? baseColor : .systemGreen)
        }
    }

    private static func drawMiniBattery(
        x: CGFloat,
        height: CGFloat,
        percentage: Int,
        strokeColor: NSColor,
        fillColor: NSColor
    ) {
        let bodyHeight: CGFloat = 9.5
        let bodyY = round((height - bodyHeight) / 2.0)
        let bodyRect = NSRect(x: x + 0.5, y: bodyY + 0.5, width: batteryBodyWidth - 1.0, height: bodyHeight - 1.0)
        let bodyPath = NSBezierPath(roundedRect: bodyRect, xRadius: 2.2, yRadius: 2.2)
        bodyPath.lineWidth = 1.0
        strokeColor.setStroke()
        bodyPath.stroke()

        // Positive terminal nub on right side
        let capHeight: CGFloat = 3.8
        let capY = round((height - capHeight) / 2.0)
        let capRect = NSRect(x: x + batteryBodyWidth + 0.8, y: capY, width: batteryCapWidth, height: capHeight)
        let capPath = NSBezierPath(roundedRect: capRect, xRadius: 0.9, yRadius: 0.9)
        strokeColor.setFill()
        capPath.fill()

        // Inner fill bar
        let inset: CGFloat = 2.0
        let maxFillWidth = max(0, batteryBodyWidth - inset * 2)
        let ratio = CGFloat(max(0, min(100, percentage))) / 100.0
        let fillWidth = max(ratio > 0 ? 1.5 : 0, maxFillWidth * ratio)
        if fillWidth > 0 {
            let fillRect = NSRect(
                x: x + inset,
                y: bodyY + inset,
                width: fillWidth,
                height: bodyHeight - inset * 2
            )
            let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: 1.0, yRadius: 1.0)
            fillColor.setFill()
            fillPath.fill()
        }
    }

    private static func renderDisconnected(appearance: NSAppearance) -> NSImage {
        let icon = makeSymbol(name: "keyboard", pointSize: 13.5, weight: .regular)
        let iconSize = icon?.size ?? NSSize(width: 16, height: 12)
        let dash = "–"
        let dashSize = (dash as NSString).size(withAttributes: [.font: textFont])
        let width = ceil(2 + iconSize.width + 4 + dashSize.width + 2)
        let height: CGFloat = 22

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            appearance.performAsCurrentDrawingAppearance {
                let dim = NSColor.black.withAlphaComponent(0.45)
                var x: CGFloat = 2
                if let icon {
                    let y = round((height - iconSize.height) / 2.0)
                    drawTintedSymbol(icon, in: NSRect(origin: NSPoint(x: x, y: y), size: iconSize), color: dim)
                    x += iconSize.width + 4
                }
                let textY = floor((height - dashSize.height) / 2.0) + 0.5
                (dash as NSString).draw(at: NSPoint(x: x, y: textY), withAttributes: [
                    .font: textFont,
                    .foregroundColor: dim
                ])
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
