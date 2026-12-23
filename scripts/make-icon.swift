import AppKit
// Draws AgentScope's app icon (a dark tile with a CPU-load graph) into an .iconset, for iconutil.
let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
func draw(_ size: Int) -> Data {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let inset = s * 0.1
    let tile = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let shape = NSBezierPath(roundedRect: tile, xRadius: tile.width * 0.225, yRadius: tile.width * 0.225)
    NSGradient(starting: NSColor(calibratedWhite: 0.2, alpha: 1), ending: NSColor(calibratedWhite: 0.09, alpha: 1))!.draw(in: shape, angle: -90)
    shape.addClip()
    let values: [CGFloat] = [0.22, 0.3, 0.26, 0.42, 0.35, 0.58, 0.48, 0.7, 0.55, 0.62, 0.45, 0.52]
    let system: [CGFloat] = values.map { $0 * 0.42 }
    func path(_ v: [CGFloat], closed: Bool) -> NSBezierPath {
        let p = NSBezierPath()
        let left = tile.minX, width = tile.width, base = tile.minY + tile.height * 0.16, height = tile.height * 0.62
        for (i, value) in v.enumerated() {
            let point = NSPoint(x: left + width * CGFloat(i) / CGFloat(v.count - 1), y: base + height * value)
            i == 0 ? p.move(to: point) : p.line(to: point)
        }
        if closed { p.line(to: NSPoint(x: tile.maxX, y: tile.minY)); p.line(to: NSPoint(x: tile.minX, y: tile.minY)); p.close() }
        p.lineWidth = s * 0.022
        p.lineJoinStyle = .round
        return p
    }
    let cyan = NSColor(srgbRed: 0.06, green: 0.8, blue: 0.98, alpha: 1)
    let red = NSColor(srgbRed: 1, green: 0.23, blue: 0.25, alpha: 1)
    cyan.withAlphaComponent(0.3).setFill(); path(values, closed: true).fill()
    red.withAlphaComponent(0.35).setFill(); path(system, closed: true).fill()
    cyan.setStroke(); path(values, closed: false).stroke()
    red.setStroke(); path(system, closed: false).stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}
for base in [16, 32, 128, 256, 512] {
    try! draw(base).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base).png"))
    try! draw(base * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(base)x\(base)@2x.png"))
}
