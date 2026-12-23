import AppKit

/// Every colour the list and footer use, by role.
enum Ink: UInt8, CaseIterable {
    case background, stripe, rule, columnRule, text, text2, text3, hover, press, accent, onAccent, onAccent2, detail
    case orange, ok, warn, high
    case boxBorder, box, boxDivider, boxTitle, red, blue
    case pressureNormal, pressureWarning, pressureCritical, pressureNormalEdge, pressureWarningEdge, pressureCriticalEdge
}

/// Colours measured from Activity Monitor (macOS 27), so AgentScope reads as its sibling.
struct Theme {
    let isDark: Bool
    private let colors: [CGColor]

    static let dark = Theme(isDark: true)
    static let light = Theme(isDark: false)

    init(isDark: Bool) {
        self.isDark = isDark
        colors = Ink.allCases.map { ink in
            let (dark, light) = Self.values(ink)
            let (hex, alpha) = isDark ? dark : light
            return CGColor(
                srgbRed: CGFloat(hex >> 16 & 0xff) / 255, green: CGFloat(hex >> 8 & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha
            )
        }
    }

    subscript(ink: Ink) -> CGColor { colors[Int(ink.rawValue)] }

    private typealias Value = (Int, CGFloat)

    private static func values(_ ink: Ink) -> (dark: Value, light: Value) {
        switch ink {
        case .background: ((0x212324, 1), (0xffffff, 1))
        case .stripe: ((0x2b2d2e, 1), (0xf4f5f5, 1))
        case .rule: ((0x424344, 1), (0xd0d0d0, 1))
        case .columnRule: ((0x494a4b, 1), (0xd6d6d6, 1))
        case .text: ((0xffffff, 0.9), (0x000000, 0.88))
        case .text2: ((0xffffff, 0.55), (0x000000, 0.55))
        case .text3: ((0xffffff, 0.32), (0x000000, 0.32))
        case .hover: ((0xffffff, 0.05), (0x000000, 0.04))
        case .press: ((0xffffff, 0.09), (0x000000, 0.08))
        case .accent: ((0x1f5fc6, 1), (0x0a64d6, 1))
        case .onAccent: ((0xffffff, 1), (0xffffff, 1))
        case .onAccent2: ((0xffffff, 0.75), (0xffffff, 0.75))
        case .detail: ((0x000000, 0.16), (0x000000, 0.025))
        case .orange: ((0xf0a33a, 1), (0xc77700, 1))
        case .ok: ((0x30d158, 1), (0x1f9d3f, 1))
        case .warn: ((0xffd60a, 1), (0xb58900, 1))
        case .high: ((0xff453a, 1), (0xd70015, 1))
        case .boxBorder: ((0x9c9c9c, 1), (0xb5b5b5, 1))
        case .box: ((0x2a2a2b, 1), (0xf6f6f6, 1))
        case .boxDivider: ((0x636464, 1), (0xc4c4c4, 1))
        case .boxTitle: ((0x9fa0a0, 1), (0x6e6e6e, 1))
        case .red: ((0xff3a41, 1), (0xd23a3a, 1))
        case .blue: ((0x0fccfb, 1), (0x0a9fd0, 1))
        case .pressureNormal: ((0x1a681c, 1), (0x8fd694, 1))
        case .pressureWarning: ((0x7c6e11, 1), (0xecd96a, 1))
        case .pressureCritical: ((0x7c1c18, 1), (0xf0958f, 1))
        case .pressureNormalEdge: ((0x1d8426, 1), (0x1d8426, 1))
        case .pressureWarningEdge: ((0xb49e14, 1), (0xb49e14, 1))
        case .pressureCriticalEdge: ((0xb42a22, 1), (0xb42a22, 1))
        }
    }
}
