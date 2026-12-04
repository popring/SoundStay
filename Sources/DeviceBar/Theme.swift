import AppKit

/// How the battery looks in the menu bar. Classic copies the system icon (so it can stand in for it);
/// the others look nothing like it, and turn red when low / green while charging.
enum BatteryTheme: String, CaseIterable {
    case classic, capsule, ring, number, hearts, mood, coffee, gauge

    static var current: BatteryTheme {
        BatteryTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .classic
    }

    var title: String {
        switch self {
        case .classic: return L("经典", "Classic")
        case .capsule: return L("胶囊", "Capsule")
        case .ring:    return L("圆环", "Ring")
        case .number:  return L("数字", "Number")
        case .hearts:  return L("像素血条", "Hearts")
        case .mood:    return L("表情", "Mood")
        case .coffee:  return L("咖啡", "Coffee")
        case .gauge:   return L("仪表", "Gauge")
        }
    }

    /// Image plus button title (only Classic uses the title, like the system icon's percentage).
    func render(percent: Int?, charging: Bool, lowLine: Int) -> (image: NSImage?, title: String) {
        let p = percent ?? 0
        let color: NSColor = charging ? .systemGreen : (percent.map { $0 <= lowLine } ?? false) ? .systemRed : .labelColor
        let text = percent.map { "\($0)" } ?? "—"
        switch self {
        case .classic:
            let symbol: String
            switch p {
            case _ where charging: symbol = "battery.100percent.bolt"
            case ...10: symbol = "battery.0percent"
            case ...25: symbol = "battery.25percent"
            case ...50: symbol = "battery.50percent"
            case ...75: symbol = "battery.75percent"
            default:    symbol = "battery.100percent"
            }
            let image = NSImage(systemSymbolName: symbol, accessibilityDescription: L("电量", "Battery"))
            image?.isTemplate = true
            return (image, percent.map { " \($0)%" } ?? "")

        case .capsule:   // percentage cut out of a filled battery
            let font = NSFont.monospacedDigitSystemFont(ofSize: 9.5, weight: .heavy)
            let label = NSAttributedString(string: text, attributes: [.font: font])
            let body = NSRect(x: 0.5, y: 3, width: max(25, label.size().width + 8), height: 12)
            return (draw(width: body.maxX + 3) {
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

        case .hearts:   // three 8-bit hearts, half-heart steps; green while charging (regenerating)
            let pat = [".XX.XX.", "XXXXXXX", "XXXXXXX", ".XXXXX.", "..XXX..", "...X..."]
            let px: CGFloat = 1.5, halves = percent.map { $0 <= 0 ? 0 : max(1, Int((Double($0) / 100 * 6).rounded())) } ?? 0
            let label = Self.percentLabel(text)
            return (draw(width: 36 + 3 + label.size().width) {
                let fill: NSColor = charging ? .systemGreen : .systemRed
                for i in 0..<3 {
                    let x0 = CGFloat(i) * 12, full = halves >= 2 * i + 2, half = halves == 2 * i + 1
                    for (r, row) in pat.enumerated() {
                        for (c, ch) in row.enumerated() where ch == "X" {
                            let lit = full || (half && c < 4)
                            (lit ? fill : NSColor.labelColor.withAlphaComponent(0.22)).setFill()
                            NSRect(x: x0 + CGFloat(c) * px, y: 4.5 + CGFloat(5 - r) * px, width: px, height: px).fill()
                        }
                    }
                    if full {   // the little shine every 8-bit heart has
                        NSColor.white.withAlphaComponent(0.85).setFill()
                        NSRect(x: x0 + px, y: 4.5 + 4 * px, width: px, height: px).fill()
                    }
                }
                label.draw(at: NSPoint(x: 39, y: 9 - label.size().height / 2))
            }, "")

        case .mood:   // a face that gets worried as the battery drains, blissful while charging
            let label = Self.percentLabel(text)
            return (draw(width: 16 + 3 + label.size().width) {
                let face = NSBezierPath(ovalIn: NSRect(x: 0.5, y: 1.5, width: 15, height: 15))
                (p <= lowLine && !charging ? NSColor.systemOrange : NSColor.systemYellow).setFill(); face.fill()
                NSColor.black.withAlphaComponent(0.25).setStroke(); face.lineWidth = 0.8; face.stroke()
                let ink = NSColor.black.withAlphaComponent(0.85)
                ink.setStroke(); ink.setFill()
                let line = { (a: NSPoint, b: NSPoint, ctrl: NSPoint) in
                    let path = NSBezierPath(); path.move(to: a); path.curve(to: b, controlPoint1: ctrl, controlPoint2: ctrl)
                    path.lineWidth = 1.3; path.lineCapStyle = .round; path.stroke()
                }
                if charging {   // ^ ^ and a big open grin
                    line(NSPoint(x: 4, y: 10), NSPoint(x: 7, y: 10), NSPoint(x: 5.5, y: 12.5))
                    line(NSPoint(x: 9, y: 10), NSPoint(x: 12, y: 10), NSPoint(x: 10.5, y: 12.5))
                    let grin = NSBezierPath(); grin.move(to: NSPoint(x: 4.5, y: 7.5))
                    grin.curve(to: NSPoint(x: 11.5, y: 7.5), controlPoint1: NSPoint(x: 5.5, y: 3), controlPoint2: NSPoint(x: 10.5, y: 3))
                    grin.close(); grin.fill()
                } else {
                    NSBezierPath(ovalIn: NSRect(x: 4.5, y: 9.5, width: 2, height: 2.4)).fill()
                    NSBezierPath(ovalIn: NSRect(x: 9.5, y: 9.5, width: 2, height: 2.4)).fill()
                    switch p {
                    case 60...: line(NSPoint(x: 4.5, y: 7), NSPoint(x: 11.5, y: 7), NSPoint(x: 8, y: 3.2))
                    case 35...: line(NSPoint(x: 5, y: 6.5), NSPoint(x: 11, y: 6.5), NSPoint(x: 8, y: 4.8))
                    case (lowLine + 1)...: line(NSPoint(x: 5.5, y: 5.8), NSPoint(x: 10.5, y: 5.8), NSPoint(x: 8, y: 5.8))
                    default:
                        line(NSPoint(x: 5, y: 4.8), NSPoint(x: 11, y: 4.8), NSPoint(x: 8, y: 7.8))
                        let drop = NSBezierPath(); drop.move(to: NSPoint(x: 13.5, y: 16))   // a bead of sweat
                        drop.curve(to: NSPoint(x: 13.5, y: 11), controlPoint1: NSPoint(x: 11.3, y: 12.8), controlPoint2: NSPoint(x: 11.8, y: 11))
                        drop.curve(to: NSPoint(x: 13.5, y: 16), controlPoint1: NSPoint(x: 15.2, y: 11), controlPoint2: NSPoint(x: 15.7, y: 12.8))
                        NSColor.systemBlue.setFill(); drop.fill()
                    }
                }
                label.draw(at: NSPoint(x: 19, y: 9 - label.size().height / 2))
            }, "")

        case .coffee:   // a mug that empties as you go; steaming while it's being refilled
            let label = Self.percentLabel(text)
            return (draw(width: 17 + 3 + label.size().width) {
                let body = NSRect(x: 1, y: 1.5, width: 11, height: 10.5)
                let mug = NSBezierPath()
                mug.move(to: NSPoint(x: body.minX, y: body.maxY))
                mug.line(to: NSPoint(x: body.minX, y: body.minY + 2.5))
                mug.appendArc(from: NSPoint(x: body.minX, y: body.minY), to: NSPoint(x: body.midX, y: body.minY), radius: 2.5)
                mug.appendArc(from: NSPoint(x: body.maxX, y: body.minY), to: NSPoint(x: body.maxX, y: body.midY), radius: 2.5)
                mug.line(to: NSPoint(x: body.maxX, y: body.maxY))
                NSGraphicsContext.saveGraphicsState()
                mug.addClip()
                let level = p <= 0 ? 0 : 1.6 + (body.height - 2.8) * CGFloat(p) / 100   // start above the rounded bottom so low levels still read
                NSColor(srgbRed: 0.52, green: 0.31, blue: 0.16, alpha: 1).setFill()
                NSRect(x: body.minX, y: body.minY, width: body.width, height: level).fill()
                if p > 3 {
                    NSColor(srgbRed: 0.85, green: 0.64, blue: 0.42, alpha: 1).setFill()   // crema
                    NSRect(x: body.minX, y: body.minY + level - 1.2, width: body.width, height: 1.2).fill()
                }
                NSGraphicsContext.restoreGraphicsState()
                NSColor.labelColor.setStroke()
                mug.lineWidth = 1.4; mug.lineJoinStyle = .round; mug.stroke()
                let handle = NSBezierPath()
                handle.appendArc(withCenter: NSPoint(x: body.maxX, y: 7), radius: 2.9, startAngle: 75, endAngle: -75, clockwise: true)
                handle.lineWidth = 1.4; handle.stroke()
                if charging {
                    NSColor.labelColor.withAlphaComponent(0.6).setStroke()
                    for x in [4.0, 8.0] {
                        let steam = NSBezierPath(); steam.move(to: NSPoint(x: x, y: 13))
                        steam.curve(to: NSPoint(x: x, y: 17.5), controlPoint1: NSPoint(x: x + 1.8, y: 14.5), controlPoint2: NSPoint(x: x - 1.8, y: 16))
                        steam.lineWidth = 1.1; steam.lineCapStyle = .round; steam.stroke()
                    }
                }
                label.draw(at: NSPoint(x: 20, y: 9 - label.size().height / 2))
            }, "")

        case .gauge:   // a fuel gauge: red / yellow / green arc and a needle
            let label = Self.percentLabel(text)
            let lead: CGFloat = charging ? 8 : 0
            return (draw(width: 19 + 3 + lead + label.size().width) {
                let c = NSPoint(x: 9.5, y: 4), r: CGFloat = 7.8
                for (from, to, col) in [(0.0, 0.2, NSColor.systemRed), (0.2, 0.5, .systemYellow), (0.5, 1.0, .systemGreen)] {
                    let arc = NSBezierPath()
                    arc.appendArc(withCenter: c, radius: r, startAngle: 180 - 180 * from, endAngle: 180 - 180 * to + 2, clockwise: true)
                    arc.lineWidth = 2.6; col.setStroke(); arc.stroke()
                }
                let a = (180 - 180 * CGFloat(p) / 100) * .pi / 180
                let needle = NSBezierPath(); needle.move(to: c)
                needle.line(to: NSPoint(x: c.x + cos(a) * (r - 1.2), y: c.y + sin(a) * (r - 1.2)))
                needle.lineWidth = 1.6; needle.lineCapStyle = .round
                NSColor.labelColor.setStroke(); needle.stroke()
                NSColor.labelColor.setFill(); NSBezierPath(ovalIn: NSRect(x: c.x - 1.8, y: c.y - 1.8, width: 3.6, height: 3.6)).fill()
                if charging { Self.bolt(in: NSRect(x: 21, y: 5, width: 6, height: 8), .systemGreen) }
                label.draw(at: NSPoint(x: 22 + lead, y: 9 - label.size().height / 2))
            }, "")
        }
    }

    private static func percentLabel(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text + "%", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold),
                                                           .foregroundColor: NSColor.labelColor])
    }

    /// Drawn at display time, so labelColor follows the menu bar's light / dark look.
    private func draw(width: CGFloat, _ body: @escaping () -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: ceil(width), height: 18), flipped: false) { _ in body(); return true }
        image.isTemplate = false
        return image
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
