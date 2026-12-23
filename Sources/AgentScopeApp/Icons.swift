import AppKit

/// Process icons drawn once at the size they are shown, so no full-size app icon stays in memory.
final class Icons {
    /// Rex tiles are 59:46; every icon sits in a box of that shape so names line up whatever the icon.
    static let aspect = 59.0 / 46.0
    private struct Key: Hashable {
        let name: String
        let height: CGFloat
        let isDark: Bool
    }

    private var images: [Key: CGImage?] = [:]

    /// A Rex tile ("r:node"), an app's own icon ("a:/…/X.app"), a system symbol ("s:moon"), or the generic executable ("x"); upside down, for the list's top-left origin.
    func image(_ name: String, height: CGFloat, isDark: Bool, scale: CGFloat) -> CGImage? {
        let key = Key(name: name, height: height * scale, isDark: isDark)
        if let known = images[key] { return known }
        let image = autoreleasepool { render(name, height: height, isDark: isDark, scale: scale) }
        images[key] = .some(image)
        return image
    }

    func menuImage(_ name: String) -> NSImage? {
        guard let source = source(name)?.copy() as? NSImage else { return nil }
        source.size = NSSize(width: name.hasPrefix("r:") ? 16 * Self.aspect : 18, height: name.hasPrefix("r:") ? 16 : 18)
        return source
    }

    private func render(_ name: String, height: CGFloat, isDark: Bool, scale: CGFloat) -> CGImage? {
        guard let source = source(name) else { return nil }
        let width = (height * Self.aspect).rounded()
        // App icons carry their own margin, so they are drawn a little larger than a tile.
        let side = height * 1.2
        let box = name.hasPrefix("r:")
            ? NSRect(x: 0, y: (side - height) / 2, width: width, height: height)
            : NSRect(x: (width - side) / 2, y: 0, width: side, height: side)
        guard let context = CGContext(
            data: nil, width: Int(width * scale), height: Int((side * scale).rounded(.up)), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        ) else { return nil }
        // macOS renders and keeps an icon at the size asked for: 256 pixels square unless told otherwise.
        source.size = box.size
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: scale, y: -scale)
        context.interpolationQuality = .high
        NSAppearance(named: isDark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
            source.draw(in: box)
            NSGraphicsContext.restoreGraphicsState()
        }
        return context.makeImage()
    }

    private func source(_ name: String) -> NSImage? {
        if name.hasPrefix("a:") { return NSWorkspace.shared.icon(forFile: String(name.dropFirst(2))) }
        if name.hasPrefix("r:") {
            return Bundle.main.url(forResource: String(name.dropFirst(2)), withExtension: "png", subdirectory: "icons").flatMap(NSImage.init(contentsOf:))
        }
        if name.hasPrefix("s:") {
            return NSImage(systemSymbolName: String(name.dropFirst(2)), accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .regular).applying(.init(paletteColors: [.systemIndigo])))
        }
        return NSWorkspace.shared.icon(for: .unixExecutable)
    }
}
