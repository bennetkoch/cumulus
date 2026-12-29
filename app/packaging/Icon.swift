import AppKit

// The cloud is rendered once at full resolution. Keep it unmasked on the phone.
let tile = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("Cumulus.png")
guard let picture = NSImage(contentsOf: tile),
      let illustration = picture.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fatalError("Missing packaging/Cumulus.png")
}
let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let phone = CommandLine.arguments.dropFirst(2).first == "--phone"
for base in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = base * scale
        if phone && size != 1024 { continue }
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let ns = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.current = ns
        let ctx = ns.cgContext
        ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        func color(_ value: Int, _ alpha: CGFloat = 1) -> CGColor {
            NSColor(
                srgbRed: CGFloat(value >> 16) / 255, green: CGFloat((value >> 8) & 255) / 255,
                blue: CGFloat(value & 255) / 255, alpha: alpha
            ).cgColor
        }
        let square = CGRect(x: 99, y: 99, width: 826, height: 826)
        let shape = CGPath(roundedRect: square, cornerWidth: 188, cornerHeight: 188, transform: nil)
        if !phone {
            ctx.setShadow(offset: CGSize(width: 0, height: -13), blur: 24, color: color(0x123060, 0.34))
            ctx.addPath(shape)
            ctx.setFillColor(color(0x2e78d8))
            ctx.fillPath()
            ctx.setShadow(offset: .zero, blur: 0, color: nil)
            ctx.addPath(shape)
            ctx.clip()
        }
        ctx.interpolationQuality = .high
        ctx.draw(illustration, in: phone ? CGRect(x: 0, y: 0, width: 1024, height: 1024) : square)
        if !phone {
            ctx.addPath(shape)
            ctx.setStrokeColor(color(0xffffff, 0.45))
            ctx.setLineWidth(9)
            ctx.strokePath()
        }
        ns.flushGraphics()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 1 ? "" : "@2x"
        let name = phone ? "Kontur.png" : "icon_\(base)x\(base)\(suffix).png"
        var target = bitmap
        if phone {
            let rgb = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 3,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 24)!
            for y in 0..<size {
                let row = bitmap.bitmapData!.advanced(by: y * bitmap.bytesPerRow)
                let dest = rgb.bitmapData!.advanced(by: y * rgb.bytesPerRow)
                for x in 0..<size {
                    precondition(row[4 * x + 3] == 255)
                    dest[x * 3] = row[x * 4]
                    dest[x * 3 + 1] = row[x * 4 + 1]
                    dest[x * 3 + 2] = row[x * 4 + 2]
                }
            }
            target = rgb
        }
        try target.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent(name))
    }
}
