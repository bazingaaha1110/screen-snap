import AppKit

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift scripts/make-icon.swift <iconset-directory>\n".utf8))
    exit(2)
}

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let sizes: [(String, Int)] = [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64), ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)]
for (name, size) in sizes {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let shape = NSBezierPath(roundedRect: NSRect(x: 56, y: 56, width: 912, height: 912), xRadius: 205, yRadius: 205)
    NSGradient(starting: NSColor(calibratedRed: 0.12, green: 0.51, blue: 0.98, alpha: 1), ending: NSColor(calibratedRed: 0.06, green: 0.30, blue: 0.86, alpha: 1))!.draw(in: shape, angle: -55)
    NSColor.white.withAlphaComponent(0.98).setStroke()
    let corners = NSBezierPath()
    corners.lineWidth = 55
    corners.lineCapStyle = .round
    corners.lineJoinStyle = .round
    for (x, y, dx, dy) in [(280.0, 280.0, 1.0, 1.0), (744, 280, -1, 1), (280, 744, 1, -1), (744, 744, -1, -1)] {
        corners.move(to: NSPoint(x: x + 115 * dx, y: y))
        corners.line(to: NSPoint(x: x, y: y))
        corners.line(to: NSPoint(x: x, y: y + 115 * dy))
    }
    corners.stroke()
    let mark = NSBezierPath()
    mark.lineWidth = 48
    mark.lineCapStyle = .round
    mark.lineJoinStyle = .round
    mark.move(to: NSPoint(x: 426, y: 500))
    mark.line(to: NSPoint(x: 485, y: 441))
    mark.line(to: NSPoint(x: 605, y: 574))
    NSColor.white.setStroke()
    mark.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let data = bitmap.representation(using: .png, properties: [:])!
    try data.write(to: directory.appendingPathComponent(name + ".png"), options: .atomic)
}
