import AppKit

/// Renders app bundle icons ("a:/Applications/X.app") and the generic executable icon ("x") to PNG.
/// Rex tiles ("r:node") are SVGs the UI serves itself.
public final class IconStore {
    private static let pixels = 64
    private var cache: [String: Data] = [:]
    private let lock = NSLock()

    public init() {}

    public func png(key: String, dark: Bool) -> Data? {
        let cacheKey = "\(key)|\(dark)"
        lock.lock()
        defer { lock.unlock() }
        if let data = cache[cacheKey] { return data }
        guard let image = image(for: key) else { return nil }
        let data = render(image, dark: dark)
        cache[cacheKey] = data
        return data
    }

    private func image(for key: String) -> NSImage? {
        if key.hasPrefix("a:") { return NSWorkspace.shared.icon(forFile: String(key.dropFirst(2))) }
        if key == "x" { return NSWorkspace.shared.icon(forFile: "/bin/ls") }
        return nil
    }

    private func render(_ image: NSImage, dark: Bool) -> Data? {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Self.pixels, pixelsHigh: Self.pixels, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        let side = CGFloat(Self.pixels)
        let box = NSRect(x: 0, y: 0, width: side, height: side)
        let aspect = image.size.width / max(image.size.height, 1)
        let target = aspect >= 1
            ? NSRect(x: box.minX, y: box.midY - box.width / aspect / 2, width: box.width, height: box.width / aspect)
            : NSRect(x: box.midX - box.height * aspect / 2, y: box.minY, width: box.height * aspect, height: box.height)
        NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            image.draw(in: target)
            NSGraphicsContext.restoreGraphicsState()
        }
        return rep.representation(using: .png, properties: [:])
    }
}
