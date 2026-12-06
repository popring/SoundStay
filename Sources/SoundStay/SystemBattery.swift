import AppKit

/// The system's own menu bar battery, at any level. SF Symbols draw it, but only in four steps, and their
/// one charging glyph (`battery.100percent.bolt`) is a full battery. So: their outline, filled to the real
/// level, and while charging the bolt and the gap around it, lifted out of the full charging glyph once.
enum SystemBattery {
    /// 18 pt matches the system's menu bar battery (measured against it on screen); 13 pt draws it a third smaller.
    private static let config = NSImage.SymbolConfiguration(pointSize: 18, weight: .regular)
    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(config)
    }
    private static let empty = symbol("battery.0percent")
    private static let full = symbol("battery.100percent")
    private static let charged = symbol("battery.100percent.bolt")
    /// The charging glyph's canvas. The plain battery sits inside it at the same spot, so plugging in moves nothing.
    static let size = charged?.size ?? NSSize(width: 27, height: 17)
    /// Where the plain battery goes so its body lands exactly on the charging glyph's: measured on the pixels
    /// (top edge of the body, near the left end), since the two symbols' alignment rects don't always agree.
    private static let bodyRect: NSRect = {
        guard let full, let charged else { return NSRect(origin: .zero, size: size) }
        let atBottom = NSRect(origin: .zero, size: full.size)
        let fallback = atBottom.offsetBy(dx: 0, dy: charged.alignmentRect.minY - full.alignmentRect.minY)
        guard let f = pixels(full, in: atBottom), let c = pixels(charged, in: NSRect(origin: .zero, size: size)) else { return fallback }
        let col = Int(size.width * 0.15 * scale)
        func top(_ rep: NSBitmapImageRep) -> Int? { (0..<rep.pixelsHigh).first { alpha(rep, col, $0) > 0.5 } }
        guard let tf = top(f), let tc = top(c) else { return fallback }
        return atBottom.offsetBy(dx: 0, dy: CGFloat(tf - tc) / scale)
    }()

    /// Black battery (a template image) at `percent`, with the system's bolt while charging.
    static func image(percent: Int?, charging: Bool) -> NSImage {
        let image = NSImage(size: size, flipped: false) { canvas in
            guard let empty, let full else { return false }
            empty.draw(in: bodyRect)
            if let p = percent, p > 0 {
                let x = interior.lowerBound + (interior.upperBound - interior.lowerBound) * CGFloat(min(p, 100)) / 100
                NSGraphicsContext.saveGraphicsState()
                NSRect(x: 0, y: 0, width: max(x, interior.lowerBound + 1), height: canvas.height).clip()   // 1% still shows a sliver
                full.draw(in: bodyRect)
                NSGraphicsContext.restoreGraphicsState()
            }
            if charging {
                if let parts = boltParts {
                    // The menu bar's bolt is bigger than the symbol's and pokes out above and below the body.
                    let c = parts.center, k = boltScale
                    let r = NSRect(x: c.x - c.x * k, y: c.y - c.y * k, width: canvas.width * k, height: canvas.height * k)
                    parts.gap.draw(in: r, from: .zero, operation: .destinationOut, fraction: 1)
                    parts.bolt.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
                } else {
                    charged?.draw(in: canvas)   // couldn't separate the bolt: the full charging glyph, as the system's own
                }
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = L("电量", "Battery")
        return image
    }

    // MARK: - Measured once from the symbols

    private static let scale: CGFloat = 4
    private static func pixels(_ img: NSImage, in rect: NSRect) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        img.draw(in: NSRect(x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
    private static func alpha(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }

    /// Left and right edge of the space inside the outline, in points: where the full body is solid and the empty one isn't.
    private static let interior: ClosedRange<CGFloat> = {
        let fallback: ClosedRange<CGFloat> = 4.0...23.5
        guard let empty, let full, let e = pixels(empty, in: bodyRect), let f = pixels(full, in: bodyRect) else { return fallback }
        let mid = e.pixelsHigh / 2
        let xs = (0..<e.pixelsWide).filter { alpha(f, $0, mid) > 0.5 && alpha(e, $0, mid) < 0.5 }
        guard let first = xs.first, let last = xs.last, last > first else { return fallback }
        return CGFloat(first) / scale...CGFloat(last + 1) / scale
    }()

    /// From the full charging glyph: `gap` is the cut-out outline (solid in the full battery, clear in the charging one),
    /// `bolt` the solid part it encloses. Nil if the shapes don't come apart cleanly; then the whole glyph is used.
    /// Measured on screen against the system's charging battery.
    private static let boltScale: CGFloat = 1.2

    private static let boltParts: (gap: NSImage, bolt: NSImage, center: NSPoint)? = {
        guard let full, let charged, let f = pixels(full, in: bodyRect),
              let c = pixels(charged, in: NSRect(origin: .zero, size: size)) else { return nil }
        let w = f.pixelsWide, h = f.pixelsHigh
        var gap = [CGFloat](repeating: 0, count: w * h)
        var minX = w, maxX = 0, minY = h, maxY = 0
        for y in 0..<h { for x in 0..<w {
            let a = max(0, alpha(f, x, y) - alpha(c, x, y))
            gap[y * w + x] = a
            if a > 0.5 { minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y) }
        } }
        guard maxX > minX, maxY > minY else { return nil }

        // The bolt: solid pixels of the charging glyph reachable from inside the gap without crossing it.
        let seed = (0..<((maxX - minX) * (maxY - minY))).lazy
            .map { (minX + $0 % (maxX - minX), minY + $0 / (maxX - minX)) }
            .sorted { abs($0.0 - (minX + maxX) / 2) + abs($0.1 - (minY + maxY) / 2) < abs($1.0 - (minX + maxX) / 2) + abs($1.1 - (minY + maxY) / 2) }
            .first { alpha(c, $0.0, $0.1) > 0.5 && gap[$0.1 * w + $0.0] < 0.5 }
        guard let seed else { return nil }
        var inBolt = [Bool](repeating: false, count: w * h)
        var stack = [seed], count = 0
        while let (x, y) = stack.popLast() {
            guard x >= 0, y >= 0, x < w, y < h, !inBolt[y * w + x], alpha(c, x, y) > 0.5 else { continue }
            inBolt[y * w + x] = true; count += 1
            stack += [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)]
        }
        // A leak into the body fill would make the "bolt" the whole battery.
        guard count < (maxX - minX) * (maxY - minY) / 2 else { return nil }

        func image(_ a: (Int, Int) -> CGFloat) -> NSImage? {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
            for y in 0..<h { for x in 0..<w { rep.setColor(NSColor(deviceRed: 0, green: 0, blue: 0, alpha: a(x, y)), atX: x, y: y) } }
            let img = NSImage(size: size); img.addRepresentation(rep); return img
        }
        // The bolt keeps its anti-aliased rim: soft pixels next to the solid ones.
        let bolt = image { x, y in
            if inBolt[y * w + x] { return alpha(c, x, y) }
            let near = [(x + 1, y), (x - 1, y), (x, y + 1), (x, y - 1)].contains { $0.0 >= 0 && $0.1 >= 0 && $0.0 < w && $0.1 < h && inBolt[$0.1 * w + $0.0] }
            return near ? alpha(c, x, y) : 0
        }
        guard let gapImage = image({ gap[$1 * w + $0] }), let bolt else { return nil }
        // Bitmap rows run top-down; the canvas is bottom-up.
        let center = NSPoint(x: CGFloat(minX + maxX + 1) / 2 / scale, y: size.height - CGFloat(minY + maxY + 1) / 2 / scale)
        return (gapImage, bolt, center)
    }()
}
