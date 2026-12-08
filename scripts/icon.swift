import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
func writeIcon(size: Int, name: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let tile = NSBezierPath(roundedRect: NSRect(x: 74, y: 74, width: 876, height: 876), xRadius: 196, yRadius: 196)
    NSGradient(starting: NSColor(srgbRed: 0.035, green: 0.34, blue: 0.31, alpha: 1),
               ending: NSColor(srgbRed: 0.12, green: 0.64, blue: 0.54, alpha: 1))!.draw(in: tile, angle: 60)
    NSColor(srgbRed: 0.71, green: 0.96, blue: 0.70, alpha: 1).setStroke()
    for (a,b) in [(CGPoint(x: 307,y: 689), CGPoint(x: 242,y: 735)), (CGPoint(x: 382,y: 739), CGPoint(x: 370,y: 818)), (CGPoint(x: 259,y: 601), CGPoint(x: 182,y: 615))] {
        let ray = NSBezierPath()
        ray.move(to: a)
        ray.line(to: b)
        ray.lineWidth = 29
        ray.lineCapStyle = .round
        ray.stroke()
    }
    let points = [CGPoint(x: 353,y: 664), CGPoint(x: 401,y: 274), CGPoint(x: 503,y: 383),
                  CGPoint(x: 594,y: 228), CGPoint(x: 674,y: 275), CGPoint(x: 583,y: 426), CGPoint(x: 734,y: 449)]
    let pointer = NSBezierPath()
    pointer.move(to: points[0])
    for point in points.dropFirst() { pointer.line(to: point) }
    pointer.close()
    pointer.lineWidth = 15
    pointer.lineJoinStyle = .round
    NSColor.white.set()
    pointer.fill()
    pointer.stroke()
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: dir.appendingPathComponent(name))
}
for size in [16, 32, 128, 256, 512] {
    try writeIcon(size: size, name: "icon_\(size)x\(size).png")
    try writeIcon(size: size * 2, name: "icon_\(size)x\(size)@2x.png")
}
