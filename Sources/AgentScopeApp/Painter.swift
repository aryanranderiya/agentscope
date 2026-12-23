import AppKit

enum Face: UInt8 {
    case body, bodyMedium, bodyBold, title, small, tiny, tinyBold, mono, monoSmall

    fileprivate static let fonts: [CTFont] = [
        digits(12, .regular), digits(12, .medium), digits(12, .semibold), digits(13, .semibold), digits(11, .regular),
        digits(10, .regular), digits(9, .bold), mono(11), mono(10.5),
    ]

    private static func digits(_ size: CGFloat, _ weight: NSFont.Weight) -> CTFont { NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight) }
    private static func mono(_ size: CGFloat) -> CTFont { NSFont.monospacedSystemFont(ofSize: size, weight: .regular) }

    var font: CTFont { Self.fonts[Int(rawValue)] }
}

/// Draws text, boxes and icons into a top-left-origin bitmap. Lines of text are laid out once and kept while they stay on screen.
final class Painter {
    enum Align { case left, center, right }

    private struct LineKey: Hashable {
        let text: String
        let face: Face
        let ink: Ink
        let width: CGFloat
    }

    private struct Line {
        let line: CTLine
        let width: CGFloat
        let rise: CGFloat
        var usedInFrame: Int
    }

    private var lines: [LineKey: Line] = [:]
    private var frame = 0
    private let icons: Icons
    private(set) var context: CGContext!
    private(set) var theme = Theme.dark
    private var scale: CGFloat = 2

    init(icons: Icons) {
        self.icons = icons
    }

    func begin(_ context: CGContext, theme: Theme, scale: CGFloat) {
        if theme.isDark != self.theme.isDark { lines.removeAll() }
        self.context = context
        self.theme = theme
        self.scale = scale
        frame += 1
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        context.setShouldSmoothFonts(false)
    }

    /// Forgets text no longer on screen, keeping the last few frames' for scrolling back and forth.
    func end() {
        context = nil
        if lines.count > 600 { lines = lines.filter { frame - $0.value.usedInFrame < 3 } }
    }

    func fill(_ rect: CGRect, _ ink: Ink, alpha: CGFloat = 1) {
        context.setFillColor(theme[ink])
        if alpha < 1 { context.setAlpha(alpha) }
        context.fill(rect)
        if alpha < 1 { context.setAlpha(1) }
    }

    func rounded(_ rect: CGRect, radius: CGFloat, _ ink: Ink) {
        context.setFillColor(theme[ink])
        context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
        context.fillPath()
    }

    func stroke(_ points: [CGPoint], _ ink: Ink, width: CGFloat = 1, round: Bool = false) {
        context.setStrokeColor(theme[ink])
        context.setLineWidth(width)
        context.setLineCap(round ? .round : .butt)
        context.addLines(between: points)
        context.strokePath()
    }

    func icon(_ name: String, x: CGFloat, midY: CGFloat, height: CGFloat) {
        guard let image = icons.image(name, height: height, isDark: theme.isDark, scale: scale) else { return }
        let size = CGSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
        context.draw(image, in: CGRect(origin: CGPoint(x: x, y: midY - size.height / 2), size: size))
    }

    /// Draws one line centred on midY, cut with an ellipsis at the width, and returns how wide it came out.
    @discardableResult
    func text(_ text: String, x: CGFloat, midY: CGFloat, width: CGFloat = .infinity, _ face: Face = .body, _ ink: Ink = .text, _ align: Align = .left) -> CGFloat {
        guard !text.isEmpty, width > 8 else { return 0 }
        let line = line(text, face, ink, width)
        let offset: CGFloat = switch align {
        case .left: 0
        case .center: (width - line.width) / 2
        case .right: width - line.width
        }
        context.textPosition = CGPoint(x: x + offset, y: midY + line.rise)
        CTLineDraw(line.line, context)
        return line.width
    }

    private func line(_ text: String, _ face: Face, _ ink: Ink, _ width: CGFloat) -> Line {
        let key = LineKey(text: text, face: face, ink: ink, width: width.rounded(.down))
        if var known = lines[key] {
            known.usedInFrame = frame
            lines[key] = known
            return known
        }
        let full = CTLineCreateWithAttributedString(Self.attributed(text, face, theme[ink]))
        var ascent: CGFloat = 0, descent: CGFloat = 0
        var measured = CTLineGetTypographicBounds(full, &ascent, &descent, nil)
        var drawn = full
        if measured > width {
            let dots = CTLineCreateWithAttributedString(Self.attributed("…", face, theme[ink]))
            drawn = CTLineCreateTruncatedLine(full, key.width, .end, dots) ?? full
            measured = CTLineGetTypographicBounds(drawn, nil, nil, nil)
        }
        let line = Line(line: drawn, width: measured, rise: (ascent - descent) / 2, usedInFrame: frame)
        lines[key] = line
        return line
    }

    static func attributed(_ text: String, _ face: Face, _ color: CGColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): face.font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
        ])
    }

    /// Wrapped text from the top of a box; pair with `height(ofWrapped:)`.
    func wrapped(_ text: String, in rect: CGRect, _ face: Face, _ ink: Ink) {
        let setter = CTFramesetterCreateWithAttributedString(Self.attributed(text, face, theme[ink]))
        let path = CGPath(rect: CGRect(origin: .zero, size: rect.size), transform: nil)
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.textMatrix = .identity
        CTFrameDraw(CTFramesetterCreateFrame(setter, CFRange(), path, nil), context)
        context.restoreGState()
        context.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
    }

    static func height(ofWrapped text: String, width: CGFloat, _ face: Face) -> CGFloat {
        let setter = CTFramesetterCreateWithAttributedString(attributed(text, face, .black))
        return CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil, CGSize(width: width, height: .greatestFiniteMagnitude), nil).height.rounded(.up)
    }
}
