import AppKit
import IOSurface

/// A view drawn on the CPU into two surfaces the window server reads directly.
///
/// Drawing the usual way uses the GPU, which costs an app about 75 MB of driver memory and keeps extra copies of every frame.
/// Here the hidden surface is painted, then the two swap.
class SurfaceView: NSView {
    private struct Frame {
        let surface: IOSurface
        let context: CGContext
    }

    private var frames: [Frame] = []
    private var back = 0
    let painter: Painter

    init(painter: Painter) {
        self.painter = painter
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        layer?.isOpaque = true
        layer?.contentsGravity = .topLeft
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    /// Paints the whole view; the origin is its top left.
    func paint() { fatalError("subclasses paint") }

    override var isFlipped: Bool { true }
    override var isOpaque: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        needsDisplay = true
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsDisplay = true
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func updateLayer() {
        let scale = window?.backingScaleFactor ?? 2
        let width = Int((bounds.width * scale).rounded()), height = Int((bounds.height * scale).rounded())
        guard width > 0, height > 0 else { return }
        if frames.first?.surface.width != width || frames.first?.surface.height != height {
            frames = (0..<2).map { _ in Self.makeFrame(width: width, height: height, scale: scale) }
        }
        let frame = frames[back]
        back = 1 - back
        frame.surface.lock(options: [], seed: nil)
        painter.begin(frame.context, theme: effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .dark : .light, scale: scale)
        paint()
        painter.end()
        frame.surface.unlock(options: [], seed: nil)
        layer?.contentsScale = scale
        layer?.contents = frame.surface
    }

    private static func makeFrame(width: Int, height: Int, scale: CGFloat) -> Frame {
        let bgra: UInt32 = 0x4247_5241
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard let surface = IOSurface(properties: [.width: width, .height: height, .bytesPerElement: 4, .pixelFormat: bgra]),
              let context = CGContext(
                  data: surface.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: surface.bytesPerRow, space: space,
                  bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              )
        else { fatalError("no memory for a \(width)×\(height) window") }
        if let tag = space.copyPropertyList() { IOSurfaceSetValue(surface, kIOSurfaceColorSpace, tag) }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        return Frame(surface: surface, context: context)
    }
}
