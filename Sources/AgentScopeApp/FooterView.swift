import AppKit
import Engine
import ProcessList

/// Activity Monitor's footer: a 90-point box of figures and a graph, measured from its own window.
final class FooterView: SurfaceView {
    static let height: CGFloat = 117
    private static let step: CGFloat = 3

    var content: (system: SystemFigures, metric: Metric)? { didSet { needsDisplay = true } }

    private enum Part {
        case list(CGFloat, [(String, String, Ink)])
        case graph(CGFloat, String, (CGRect) -> Void)

        var width: CGFloat {
            switch self {
            case let .list(width, _), let .graph(width, _, _): width
            }
        }
    }

    override func paint() {
        painter.fill(bounds, .background)
        painter.fill(CGRect(x: 0, y: 0, width: bounds.width, height: 1), .rule)
        guard let content else { return }
        let parts = parts(content.system, content.metric)
        let width = parts.reduce(0) { $0 + $1.width }
        let box = CGRect(x: ((bounds.width - width) / 2).rounded(), y: 13, width: width, height: 90)
        painter.rounded(box, radius: 5, .boxBorder)
        painter.rounded(box.insetBy(dx: 1, dy: 1), radius: 4, .box)
        var x = box.minX
        for (index, part) in parts.enumerated() {
            if index > 0 { painter.fill(CGRect(x: x, y: box.minY + 1, width: 1, height: box.height - 2), .boxDivider) }
            draw(part, x: x, top: box.minY)
            x += part.width
        }
    }

    private func draw(_ part: Part, x: CGFloat, top: CGFloat) {
        switch part {
        case let .list(width, rows):
            for (index, row) in rows.enumerated() {
                let midY = top + 15 + CGFloat(index) * 20
                painter.text(row.0, x: x + 11, midY: midY, .small, .text)
                painter.text(row.1, x: x + 11, midY: midY, width: width - 22, .small, row.2, .right)
                if index < rows.count - 1 { painter.fill(CGRect(x: x + 9, y: midY + 10, width: width - 18, height: 0.5), .boxBorder) }
            }
        case let .graph(width, title, draw):
            painter.text(title, x: x, midY: top + 13, width: width, .tinyBold, .boxTitle, .center)
            painter.fill(CGRect(x: x + 12, y: top + 23, width: width - 24, height: 0.5), .boxBorder)
            draw(CGRect(x: x + 1, y: top + 26, width: width - 1, height: 63))
        }
    }

    private func parts(_ system: SystemFigures, _ metric: Metric) -> [Part] {
        let memory = system.memory, cpu = system.cpu
        let percent = { (value: Double) in Format.decimal(value, 2) + "%" }
        switch metric {
        case .memory:
            return [
                .graph(192, "MEMORY PRESSURE") { [self] in pressure(memory.history, in: $0) },
                .list(196, [
                    ("Physical Memory:", Format.bytes(memory.physicalBytes), .text), ("Memory Used:", Format.bytes(memory.usedBytes), .text),
                    ("Cached Files:", Format.bytes(memory.cachedFilesBytes), .text), ("Swap Used:", Format.bytes(memory.swapUsedBytes), .text),
                ]),
                .list(192, [
                    ("App Memory:", Format.bytes(memory.appBytes), .text), ("Wired Memory:", Format.bytes(memory.wiredBytes), .text),
                    ("Compressed:", Format.bytes(memory.compressedBytes), .text),
                ]),
            ]
        case .disk:
            return [.list(300, [
                ("Data read/sec:", Format.rate(system.disk.readBytesPerSec), .blue), ("Data written/sec:", Format.rate(system.disk.writtenBytesPerSec), .red),
            ])]
        case .cpu, .energy:
            return [
                .list(196, [("System:", percent(cpu.systemPct), .red), ("User:", percent(cpu.userPct), .blue), ("Idle:", percent(cpu.idlePct), .text)]),
                .graph(182, "CPU LOAD") { [self] in load(cpu.history, in: $0) },
                .list(196, [("Threads:", Format.integer(cpu.threads), .text), ("Processes:", Format.integer(cpu.processes), .text)]),
            ]
        }
    }

    private func load(_ history: [CPUPoint], in rect: CGRect) {
        area(history.map { $0.user + $0.system }, in: rect, fill: .blue, alpha: 0.3, line: .blue)
        area(history.map(\.system), in: rect, fill: .red, alpha: 0.3, line: .red)
    }

    private func pressure(_ history: [PressurePoint], in rect: CGRect) {
        let (fill, line): (Ink, Ink) = switch history.last?.level ?? .normal {
        case .normal: (.pressureNormal, .pressureNormalEdge)
        case .warning: (.pressureWarning, .pressureWarningEdge)
        case .critical: (.pressureCritical, .pressureCriticalEdge)
        }
        area(history.map(\.pct), in: rect, fill: fill, alpha: 1, line: line)
    }

    /// Straight segments between percentages, the newest at the right edge.
    private func area(_ values: [Double], in rect: CGRect, fill: Ink, alpha: CGFloat, line: Ink) {
        let shown = values.suffix(Int(rect.width / Self.step) + 1)
        guard shown.count > 1 else { return }
        let start = rect.maxX - CGFloat(shown.count - 1) * Self.step
        let edge = shown.enumerated().map { index, value in
            CGPoint(x: start + CGFloat(index) * Self.step, y: rect.maxY - 0.5 - CGFloat(min(value, 100) / 100) * (rect.height - 1))
        }
        let context = painter.context!
        context.addLines(between: [CGPoint(x: start, y: rect.maxY)] + edge + [CGPoint(x: rect.maxX, y: rect.maxY)])
        context.setFillColor(painter.theme[fill].copy(alpha: alpha)!)
        context.fillPath()
        painter.stroke(edge, line)
    }
}
