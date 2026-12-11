import AppKit

/// Draws the folder icons (like iOS folders: a grid of mini app icons on a colored tile).
enum IconRenderer {
    private static let previewCache = NSCache<NSString, NSImage>()

    // MARK: Drawing

    private static func drawTile(in s: CGFloat, top: NSColor, bottom: NSColor) -> CGRect {
        let k = s / 1024
        let rect = CGRect(x: 100 * k, y: 100 * k, width: 824 * k, height: 824 * k)
        let radius = 185 * k
        let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
        shadow.shadowBlurRadius = 22 * k
        shadow.shadowOffset = NSSize(width: 0, height: -10 * k)
        shadow.set()
        bottom.setFill()
        path.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGradient(starting: top, ending: bottom)?.draw(in: path, angle: -90)

        // Subtle gloss at the top
        NSGraphicsContext.saveGraphicsState()
        path.addClip()
        let gloss = NSBezierPath(ovalIn: CGRect(x: rect.minX - rect.width * 0.25, y: rect.midY + rect.height * 0.05,
                                                width: rect.width * 1.5, height: rect.height * 0.9))
        NSColor.white.withAlphaComponent(0.10).setFill()
        gloss.fill()
        NSGraphicsContext.restoreGraphicsState()

        let inner = NSBezierPath(roundedRect: rect.insetBy(dx: 2 * k, dy: 2 * k),
                                 xRadius: radius - 2 * k, yRadius: radius - 2 * k)
        inner.lineWidth = 4 * k
        NSColor.white.withAlphaComponent(0.28).setStroke()
        inner.stroke()
        return rect
    }

    static func drawFolder(apps: [String], colorIndex: Int, size s: CGFloat) {
        let k = s / 1024
        let color = paletteColor(colorIndex)
        let tile = drawTile(in: s, top: color.top, bottom: color.bottom)

        if apps.isEmpty {
            let cfg = NSImage.SymbolConfiguration(pointSize: 340 * k, weight: .medium)
                .applying(NSImage.SymbolConfiguration(paletteColors: [NSColor.white.withAlphaComponent(0.9)]))
            if let sym = NSImage(systemSymbolName: "square.grid.2x2", accessibilityDescription: nil)?
                .withSymbolConfiguration(cfg) {
                let sz = sym.size
                sym.draw(in: CGRect(x: tile.midX - sz.width / 2, y: tile.midY - sz.height / 2,
                                    width: sz.width, height: sz.height))
            }
            return
        }

        let grid = apps.count <= 4 ? 2 : 3
        let items = Array(apps.prefix(grid * grid))
        let inner = tile.insetBy(dx: (grid == 2 ? 92 : 78) * k, dy: (grid == 2 ? 92 : 78) * k)
        let gap = (grid == 2 ? 56 : 34) * k
        let cell = (inner.width - gap * CGFloat(grid - 1)) / CGFloat(grid)

        for (i, path) in items.enumerated() {
            let row = i / grid, col = i % grid
            let x = inner.minX + CGFloat(col) * (cell + gap)
            let y = inner.maxY - CGFloat(row + 1) * cell - CGFloat(row) * gap
            // App icons carry ~10 % padding themselves – scale up slightly.
            let r = CGRect(x: x, y: y, width: cell, height: cell).insetBy(dx: -cell * 0.09, dy: -cell * 0.09)
            IconCache.icon(path).draw(in: r, from: .zero, operation: .sourceOver, fraction: 1)
        }
    }

    /// Icon of the manager app itself.
    static func drawAppLogo(size s: CGFloat) {
        let k = s / 1024
        let tile = drawTile(in: s, top: NSColor(hex: 0x3A4150), bottom: NSColor(hex: 0x16191F))

        // Dock bar at the bottom
        let bar = CGRect(x: tile.minX + 90 * k, y: tile.minY + 92 * k, width: tile.width - 180 * k, height: 110 * k)
        NSColor.white.withAlphaComponent(0.22).setFill()
        NSBezierPath(roundedRect: bar, xRadius: 40 * k, yRadius: 40 * k).fill()

        // Three mini folders on the bar, the middle one "opened" above
        let colors = [0, 2, 6, 4]
        let small: CGFloat = 76 * k
        for (i, c) in [colors[0], -1, colors[2]].enumerated() {
            let x = tile.midX - small / 2 + CGFloat(i - 1) * 190 * k
            let r = CGRect(x: x, y: bar.midY - small / 2, width: small, height: small)
            let path = NSBezierPath(roundedRect: r, xRadius: 18 * k, yRadius: 18 * k)
            if c < 0 {
                NSColor.white.withAlphaComponent(0.92).setFill()
                path.fill()
            } else {
                let p = paletteColor(c)
                NSGradient(starting: p.top, ending: p.bottom)?.draw(in: path, angle: -90)
            }
        }

        // Large popup with a 2x2 grid
        let pop = CGRect(x: tile.midX - 210 * k, y: bar.maxY + 70 * k, width: 420 * k, height: 420 * k)
        NSColor.white.withAlphaComponent(0.92).setFill()
        NSBezierPath(roundedRect: pop, xRadius: 70 * k, yRadius: 70 * k).fill()
        let g: CGFloat = 36 * k
        let cell = (pop.width - 3 * g) / 2
        for i in 0..<4 {
            let row = i / 2, col = i % 2
            let r = CGRect(x: pop.minX + g + CGFloat(col) * (cell + g),
                           y: pop.maxY - g - CGFloat(row + 1) * cell - CGFloat(row) * g,
                           width: cell, height: cell)
            let p = paletteColor(colors[i])
            NSGradient(starting: p.top, ending: p.bottom)?
                .draw(in: NSBezierPath(roundedRect: r, xRadius: 34 * k, yRadius: 34 * k), angle: -90)
        }
        // Arrow pointing at the Dock
        let tri = NSBezierPath()
        tri.move(to: CGPoint(x: tile.midX - 34 * k, y: pop.minY + 1))
        tri.line(to: CGPoint(x: tile.midX + 34 * k, y: pop.minY + 1))
        tri.line(to: CGPoint(x: tile.midX, y: pop.minY - 34 * k))
        tri.close()
        NSColor.white.withAlphaComponent(0.92).setFill()
        tri.fill()
    }

    // MARK: Output

    static func png(pixels: Int, draw: (CGFloat) -> Void) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return nil }
        rep.size = NSSize(width: pixels, height: pixels)
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext(bitmapImageRep: rep)
        ctx?.imageInterpolation = .high
        NSGraphicsContext.current = ctx
        draw(CGFloat(pixels))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }

    static func writeICNS(to url: URL, draw: (CGFloat) -> Void) throws {
        let fm = FileManager.default
        let set = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
        try fm.createDirectory(at: set, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: set) }
        let specs: [(String, Int)] = [
            ("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64),
            ("128x128", 128), ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512),
            ("512x512", 512), ("512x512@2x", 1024),
        ]
        for (name, px) in specs {
            guard let data = png(pixels: px, draw: draw) else { continue }
            try data.write(to: set.appendingPathComponent("icon_\(name).png"))
        }
        try? fm.removeItem(at: url)
        let status = runTool("/usr/bin/iconutil", ["-c", "icns", "-o", url.path, set.path])
        if status != 0 {
            throw NSError(domain: "DockOrdner", code: Int(status),
                          userInfo: [NSLocalizedDescriptionKey: String(localized: "iconutil failed (\(status)).")])
        }
    }

    static func preview(apps: [String], colorIndex: Int, pixels: Int) -> NSImage {
        let key = "\(colorIndex)#\(pixels)#" + apps.prefix(9).joined(separator: "|") as NSString
        if let img = previewCache.object(forKey: key) { return img }
        let data = png(pixels: pixels) { drawFolder(apps: apps, colorIndex: colorIndex, size: $0) }
        let img = data.flatMap(NSImage.init(data:)) ?? NSImage()
        img.size = NSSize(width: pixels / 2, height: pixels / 2)
        previewCache.setObject(img, forKey: key)
        return img
    }
}
