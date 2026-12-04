import AppKit

/// How the battery looks in the menu bar. Classic copies the system icon (so it can stand in for it);
/// the others look nothing like it, and turn red when low / green while charging.
enum BatteryTheme: String, CaseIterable {
    case classic, capsule, ring, number

    static var current: BatteryTheme {
        BatteryTheme(rawValue: UserDefaults.standard.string(forKey: "theme") ?? "") ?? .classic
    }

    var title: String {
        switch self {
        case .classic: return L("经典", "Classic")
        case .capsule: return L("胶囊", "Capsule")
        case .ring:    return L("圆环", "Ring")
        case .number:  return L("数字", "Number")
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
        }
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
