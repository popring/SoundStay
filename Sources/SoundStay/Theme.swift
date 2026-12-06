import AppKit

/// How the battery looks in the menu bar. Classic copies the system icon (so it can stand in for it);
/// the others look nothing like it and take their color from the level.
enum BatteryTheme: String, CaseIterable {
    case classic, capsule, ring, number, dots, moon, weather, hourglass

    static var current: BatteryTheme {
        BatteryTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .classic
    }

    /// Styles that already print the percentage.
    var showsNumber: Bool { [.classic, .capsule, .ring, .number].contains(self) }

    var title: String {
        switch self {
        case .classic: return L("经典", "Classic")
        case .capsule: return L("胶囊", "Capsule")
        case .ring:    return L("圆环", "Ring")
        case .number:  return L("数字", "Number")
        case .dots:      return L("点阵", "Dots")
        case .moon:      return L("月相", "Moon")
        case .weather:   return L("天气", "Weather")
        case .hourglass: return L("沙漏", "Hourglass")
        }
    }

    /// Image plus button title (only Classic uses the title, like the system icon's percentage).
    func render(percent: Int?, charging: Bool, lowLine: Int) -> (image: NSImage?, title: String) {
        let p = percent ?? 0
        // Color follows the level: green → yellow → orange → red at the alert line. Charging adds a bolt.
        let color: NSColor
        switch percent {
        case nil: color = .labelColor
        case let v? where v <= lowLine: color = .systemRed
        case let v? where v <= 40: color = .systemOrange
        case let v? where v <= 60: color = Self.amber
        default: color = .systemGreen
        }
        let text = percent.map { "\($0)" } ?? "—"
        switch self {
        case .classic:
            // Drawn by hand, in the footprint of SF Symbols' battery: theirs only comes in 25% steps
            // (51% showed three quarters full) and its only charging variant is a full one.
            let image = NSImage(size: NSSize(width: charging ? 29.5 : 22, height: 12), flipped: false) { _ in
                NSColor.black.set()
                let body = NSRect(x: 0, y: 0.5, width: 20, height: 11)
                let outline = NSBezierPath(roundedRect: body.insetBy(dx: 0.5, dy: 0.5), xRadius: 3.2, yRadius: 3.2)
                outline.lineWidth = 1; outline.stroke()
                NSBezierPath(roundedRect: NSRect(x: 20.8, y: 4.25, width: 1.2, height: 3.5), xRadius: 0.6, yRadius: 0.6).fill()   // the cap
                if p > 0 {   // solid from the left edge, like the system's; at least a sliver, so 1% doesn't read as empty
                    NSGraphicsContext.saveGraphicsState()
                    NSBezierPath(roundedRect: body, xRadius: 3.7, yRadius: 3.7).addClip()
                    NSRect(x: 0, y: 0, width: max(2.5, body.width * CGFloat(p) / 100), height: 12).fill()
                    NSGraphicsContext.restoreGraphicsState()
                }
                if charging { Self.bolt(in: NSRect(x: 24, y: 2, width: 5.5, height: 8), .black) }
                return true
            }
            image.isTemplate = true
            image.accessibilityDescription = L("电量", "Battery")
            return (image, percent.map { " \($0)%" } ?? "")

        case .capsule:   // percentage cut out of a filled battery
            let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .heavy)
            let label = NSAttributedString(string: text, attributes: [.font: font])
            let body = NSRect(x: 0.5, y: 3, width: max(25, label.size().width + 8), height: 12)
            return (draw(width: body.maxX + 3, bolt: charging) {
                let shape = NSBezierPath(roundedRect: body, xRadius: 3.8, yRadius: 3.8)
                color.withAlphaComponent(0.35).setFill(); shape.fill()
                NSGraphicsContext.saveGraphicsState()
                shape.addClip()
                color.setFill()
                NSRect(x: body.minX, y: body.minY, width: body.width * CGFloat(p) / 100, height: body.height).fill()
                NSGraphicsContext.restoreGraphicsState()
                color.withAlphaComponent(0.5).setFill()
                NSBezierPath(roundedRect: NSRect(x: body.maxX + 0.8, y: 7, width: 1.8, height: 4), xRadius: 0.9, yRadius: 0.9).fill()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                let s = label.size()
                label.draw(at: NSPoint(x: body.midX - s.width / 2, y: body.midY - s.height / 2))
            }, "")

        case .ring:
            let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
            let label = NSAttributedString(string: text + "%", attributes: [.font: font, .foregroundColor: NSColor.labelColor])
            return (draw(width: 19 + label.size().width) {
                let center = NSPoint(x: 8, y: 9), r: CGFloat = 6.2
                let track = NSBezierPath(); track.appendArc(withCenter: center, radius: r, startAngle: 0, endAngle: 360)
                track.lineWidth = 2.2
                NSColor.labelColor.withAlphaComponent(0.22).setStroke(); track.stroke()
                let arc = NSBezierPath()
                arc.appendArc(withCenter: center, radius: r, startAngle: 90, endAngle: 90 - 360 * CGFloat(p) / 100, clockwise: true)
                arc.lineWidth = 2.2; arc.lineCapStyle = .round
                color.setStroke(); arc.stroke()
                if charging { Self.bolt(in: NSRect(x: center.x - 3, y: center.y - 3.5, width: 6, height: 7), color) }
                label.draw(at: NSPoint(x: 18, y: 9 - label.size().height / 2))
            }, "")

        case .number:
            let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
            let label = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
            label.append(NSAttributedString(string: "%", attributes: [.font: NSFont.systemFont(ofSize: 9, weight: .semibold), .foregroundColor: color]))
            let w = label.size().width
            return (draw(width: w + (charging ? 8 : 0)) {
                label.draw(at: NSPoint(x: 0, y: 9 - label.size().height / 2))
                if charging { Self.bolt(in: NSRect(x: w + 1.5, y: 5, width: 6, height: 8), color) }
            }, "")

        // The last four are pictures only: the shape itself says how much is left (percentage in the tooltip).
        case .dots:   // dot-matrix battery: 8 columns light up from the left
            return (draw(width: 26, bolt: charging) {
                let lit = percent.map { $0 <= 0 ? 0 : max(1, Int((Double($0) / 100 * 8).rounded())) } ?? 0
                let step: CGFloat = 2.8, d: CGFloat = 1.9
                for col in 0..<8 {
                    for row in 0..<4 {
                        (col < lit ? color : NSColor.labelColor.withAlphaComponent(0.2)).setFill()
                        NSBezierPath(ovalIn: NSRect(x: 0.5 + CGFloat(col) * step, y: 3.85 + CGFloat(row) * step, width: d, height: d)).fill()
                    }
                }
                (lit == 8 ? color : NSColor.labelColor.withAlphaComponent(0.2)).setFill()   // the cap
                for row in 1...2 { NSBezierPath(ovalIn: NSRect(x: 0.5 + 8 * step, y: 3.85 + CGFloat(row) * step, width: d, height: d)).fill() }
            }, "")

        case .moon:   // full moon when full, a waning crescent as it drains; waxing (lit on the right) while charging
            return (draw(width: 17, bolt: charging) {
                let c = NSPoint(x: 8.5, y: 9), r: CGFloat = 7, f = CGFloat(p) / 100
                NSColor.labelColor.withAlphaComponent(0.18).setFill()
                NSBezierPath(ovalIn: NSRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)).fill()
                guard f > 0 else { return }
                // Lit limb = a half disc; terminator = half an ellipse whose bulge flips at half moon.
                let side: CGFloat = charging ? 1 : -1, k = side * r * (1 - 2 * f), m: CGFloat = 0.5523
                let lit = NSBezierPath()
                lit.appendArc(withCenter: c, radius: r, startAngle: 90, endAngle: -90, clockwise: side > 0)
                lit.curve(to: NSPoint(x: c.x + k, y: c.y), controlPoint1: NSPoint(x: c.x + k * m, y: c.y - r), controlPoint2: NSPoint(x: c.x + k, y: c.y - r * m))
                lit.curve(to: NSPoint(x: c.x, y: c.y + r), controlPoint1: NSPoint(x: c.x + k, y: c.y + r * m), controlPoint2: NSPoint(x: c.x + k * m, y: c.y + r))
                lit.close()
                (color == .labelColor ? NSColor.labelColor : color).setFill(); lit.fill()
            }, "")

        case .weather:   // Apple's weather symbols, colored by part: yellow sun, blue rain, clouds in the menu bar's ink
            let ink = NSColor.labelColor, sun = Self.amber, rain = NSColor.systemBlue
            let (symbol, palette): (String, [NSColor])
            switch p {
            case _ where charging: (symbol, palette) = ("sunrise.fill", [ink, sun])
            case 80...: (symbol, palette) = ("sun.max.fill", [sun])
            case 55...: (symbol, palette) = ("cloud.sun.fill", [ink, sun])
            case 35...: (symbol, palette) = ("cloud.fill", [ink])
            case (lowLine + 1)...: (symbol, palette) = ("cloud.drizzle.fill", [ink, rain])
            default: (symbol, palette) = ("cloud.bolt.rain.fill", [ink, rain])
            }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: L("电量", "Battery"))?
                .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
                    .applying(NSImage.SymbolConfiguration(paletteColors: palette)))
            image?.isTemplate = false
            return (image, "")

        case .hourglass:   // sand left in the top bulb = battery left; sand runs back up while charging
            return (draw(width: 12, bolt: charging) {
                let top: CGFloat = 16, bottom: CGFloat = 2, mid: CGFloat = 9, l: CGFloat = 1.5, rgt: CGFloat = 10.5, cx: CGFloat = 6
                let glass = NSBezierPath()
                glass.move(to: NSPoint(x: l, y: top)); glass.line(to: NSPoint(x: rgt, y: top))
                glass.curve(to: NSPoint(x: cx + 0.7, y: mid), controlPoint1: NSPoint(x: rgt, y: mid + 3), controlPoint2: NSPoint(x: cx + 0.7, y: mid + 1.5))
                glass.curve(to: NSPoint(x: rgt, y: bottom), controlPoint1: NSPoint(x: cx + 0.7, y: mid - 1.5), controlPoint2: NSPoint(x: rgt, y: mid - 3))
                glass.line(to: NSPoint(x: l, y: bottom))
                glass.curve(to: NSPoint(x: cx - 0.7, y: mid), controlPoint1: NSPoint(x: l, y: mid - 3), controlPoint2: NSPoint(x: cx - 0.7, y: mid - 1.5))
                glass.curve(to: NSPoint(x: l, y: top), controlPoint1: NSPoint(x: cx - 0.7, y: mid + 1.5), controlPoint2: NSPoint(x: l, y: mid + 3))
                glass.close()
                NSGraphicsContext.saveGraphicsState()
                glass.addClip()
                let f = CGFloat(p) / 100, bulb = top - mid - 0.8
                let sand = color == .labelColor ? NSColor.labelColor : color
                sand.setFill()
                NSRect(x: 0, y: mid + 0.4, width: 12, height: bulb * f).fill()               // top: what's left, in the state color
                if p > 0 && p < 100 { NSRect(x: cx - 0.35, y: bottom, width: 0.7, height: mid - bottom).fill() }   // the falling stream
                NSColor.labelColor.withAlphaComponent(0.3).setFill()                         // bottom: what's used, neutral
                NSRect(x: 0, y: bottom, width: 12, height: (mid - bottom - 0.8) * (1 - f)).fill()
                NSGraphicsContext.restoreGraphicsState()
                NSColor.labelColor.setStroke(); glass.lineWidth = 1.2; glass.stroke()
                NSColor.labelColor.setFill()
                NSRect(x: 0, y: top, width: 12, height: 1.4).fill(); NSRect(x: 0, y: bottom - 1.4, width: 12, height: 1.4).fill()
            }, "")
        }
    }

    /// Drawn at display time, so labelColor follows the menu bar's light / dark look.
    /// `bolt`: a charging bolt after the picture, for styles with no other place to show it.
    private func draw(width: CGFloat, bolt: Bool = false, _ body: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: ceil(width + (bolt ? 8 : 0)), height: 18), flipped: false) { _ in
            body()
            if bolt {
                NSGraphicsContext.current?.compositingOperation = .sourceOver   // Capsule leaves it on destinationOut
                Self.bolt(in: NSRect(x: width + 1.5, y: 5, width: 6, height: 8), .labelColor)
            }
            return true
        }
        image.isTemplate = false
        return image
    }

    /// systemYellow washes out on a light menu bar; a deeper amber there, the usual yellow in dark mode.
    private static let amber = NSColor(name: nil) { a in
        a.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? .systemYellow : NSColor(srgbRed: 0.86, green: 0.6, blue: 0, alpha: 1)
    }

    private static func bolt(in r: NSRect, _ color: NSColor) {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: r.minX + r.width * 0.62, y: r.maxY))
        path.line(to: NSPoint(x: r.minX, y: r.midY - r.height * 0.05))
        path.line(to: NSPoint(x: r.midX, y: r.midY - r.height * 0.05))
        path.line(to: NSPoint(x: r.minX + r.width * 0.38, y: r.minY))
        path.line(to: NSPoint(x: r.maxX, y: r.midY + r.height * 0.05))
        path.line(to: NSPoint(x: r.midX, y: r.midY + r.height * 0.05))
        path.close()
        color.setFill(); path.fill()
    }
}
