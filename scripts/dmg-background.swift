import AppKit

// dmgbuild combines the two scales into a single Retina-aware Finder background.
let output = URL(fileURLWithPath: CommandLine.arguments[1])
let size = NSSize(width: 600, height: 400)
let layout = NSRect(origin: .zero, size: size)

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale,
        pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGradient(colors: [
        NSColor(srgbRed: 1, green: 0.92, blue: 0.96, alpha: 1),
        NSColor.white,
        NSColor(srgbRed: 0.88, green: 0.95, blue: 1, alpha: 1),
    ])!.draw(in: layout, angle: -25)

    func centered(_ title: String, top: CGFloat, font: NSFont, shade: CGFloat) {
        let style: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: NSColor(white: shade, alpha: 1)
        ]
        let text = title as NSString
        let rect = text.size(withAttributes: style)
        text.draw(at: NSPoint(x: (layout.midX - rect.width / 2).rounded(),
                              y: size.height - top - rect.height), withAttributes: style)
    }
    centered("安装哔哩助理", top: 34, font: .systemFont(ofSize: 24, weight: .semibold), shade: 0.13)
    centered("将左侧的应用拖到右侧的“应用程序”文件夹", top: 75,
             font: .systemFont(ofSize: 14), shade: 0.35)

    // Finder places icons relative to the top left. AppKit draws from the bottom left.
    let y = size.height - 190
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 270, y: y))
    arrow.line(to: NSPoint(x: 330, y: y))
    arrow.move(to: NSPoint(x: 314, y: y + 16))
    arrow.line(to: NSPoint(x: 330, y: y))
    arrow.line(to: NSPoint(x: 314, y: y - 16))
    arrow.lineWidth = 6
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor(srgbRed: 0.96, green: 0.36, blue: 0.56, alpha: 1).setStroke()
    arrow.stroke()
    NSGraphicsContext.restoreGraphicsState()

    let path = scale == 1 ? output : output.deletingLastPathComponent().appendingPathComponent("background@2x.png")
    try bitmap.representation(using: .png, properties: [:])!.write(to: path)
}
