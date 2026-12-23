import AppKit
import Engine
import ProcessList

/// Where each column sits for the current width.
struct TableLayout {
    static let left: CGFloat = 10, right: CGFloat = 14, strip: CGFloat = 166
    /// Text columns by name; figures in order, left to right.
    private(set) var spans: [Column: ClosedRange<CGFloat>] = [:]
    private(set) var figures: [(column: Column, span: ClosedRange<CGFloat>)] = []
    let stripX: CGFloat

    init(width: CGFloat, view: ListView, metric: Metric) {
        var x = width - Self.right
        for column in view.columns(for: metric).reversed() {
            figures.insert((column, (x - column.width)...x), at: 0)
            x -= column.width
        }
        stripX = x - Self.strip
        let flexible = max(0, stripX - Self.left)
        switch view {
        case .owners, .breakdown: spans[.name] = Self.left...(Self.left + flexible)
        case .processes:
            let half = max(0, (flexible - Column.agent.width) / 2)
            spans[.name] = Self.left...(Self.left + half)
            spans[.agent] = (Self.left + half)...(Self.left + half + Column.agent.width)
            spans[.chat] = (Self.left + half + Column.agent.width)...max(stripX, Self.left + half + Column.agent.width)
        }
    }

    func column(at x: CGFloat) -> Column? {
        spans.first { $0.value.contains(x) }?.key ?? figures.first { $0.span.contains(x) }?.column
    }
}

extension TableView {
    private static let iconHeight: CGFloat = 18
    /// One point per reading: 150 at 2 seconds each is the last 5 minutes.
    private static let samples = 150

    var layout: TableLayout { TableLayout(width: bounds.width, view: content.view, metric: content.metric) }

    func height(of row: Row, isFirst: Bool) -> CGFloat {
        switch row {
        case .section: return isFirst ? 30 : 40
        case let .owner(group, _, _): return group.isAgent ? 44 : 30
        case .facts: return 42
        case .subhead, .member: return 24
        case .process, .ledger: return 30
        case .category: return 34
        case .part: return 24
        case let .detail(proc, chain): return detail(proc, chain).reduce(14) { $0 + $1.height + 20 }
        case .more, .empty: return 28
        }
    }

    /// In the owner view, the section whose rows are at the top; its heading stays in place.
    var stickySection: Int? {
        guard content.view == .owners, !content.rows.isEmpty else { return nil }
        return (0..<max(visibleRows.lowerBound + 1, 1)).last { if case .section = content.rows[$0] { true } else { false } }
    }

    // MARK: Header

    func paintHeader() {
        let layout = layout, midY = Self.headerHeight / 2
        painter.fill(CGRect(x: 0, y: 0, width: bounds.width, height: Self.headerHeight), .background)
        painter.fill(CGRect(x: 0, y: Self.headerHeight - 1, width: bounds.width, height: 1), .rule)
        for (column, span) in layout.spans {
            let x = span.lowerBound + (column == .name ? 18 : 8)
            if column != .name { divider(span.lowerBound) }
            let title = column == .name && content.view == .breakdown ? "Used By" : column.label
            let width = painter.text(title, x: x, midY: midY, width: span.upperBound - x - 14, .bodyBold)
            if content.sort.column == column { arrow(x: x + width + 8, midY: midY) }
        }
        divider(layout.stripX)
        painter.text(content.view == .breakdown ? "Share" : "\(content.metric == .memory ? "Memory" : "CPU"), last 5 min", x: layout.stripX + 8, midY: midY, .bodyMedium, .text2)
        for (column, span) in layout.figures {
            divider(span.lowerBound)
            let sorted = content.sort.column == column
            painter.text(column.label, x: span.lowerBound + 4, midY: midY, width: span.upperBound - span.lowerBound - (sorted ? 20 : 12), .bodyBold, .text, .right)
            if sorted { arrow(x: span.upperBound - 10, midY: midY) }
        }
    }

    private func divider(_ x: CGFloat) { painter.fill(CGRect(x: x, y: 5, width: 1, height: Self.headerHeight - 10), .columnRule) }

    private func arrow(x: CGFloat, midY: CGFloat) {
        let tip: CGFloat = content.sort.descending ? 1.5 : -1.5
        painter.stroke([CGPoint(x: x - 3, y: midY - tip), CGPoint(x: x, y: midY + tip), CGPoint(x: x + 3, y: midY - tip)], .text2, width: 1.3, round: true)
    }

    // MARK: Rows

    func paintRows() {
        let layout = layout
        painter.context.saveGState()
        painter.context.clip(to: viewport)
        for index in visibleRows { paint(content.rows[index], index, frame(ofRow: index), layout) }
        if let sticky = stickySection, tops[sticky] < offset, case let .section(section, totals) = content.rows[sticky] {
            // The next heading pushes this one up as it arrives.
            let next = (sticky + 1..<content.rows.count).first { if case .section = content.rows[$0] { true } else { false } }
            let y = min(viewport.minY, next.map { frame(ofRow: $0).minY + 10 - 30 } ?? .infinity)
            paint(section, totals, CGRect(x: 0, y: y, width: bounds.width, height: 30), layout)
        }
        painter.context.restoreGState()
    }

    private func paint(_ row: Row, _ index: Int, _ frame: CGRect, _ layout: TableLayout) {
        let isSelected = row.selection != nil && row.selection == selection
        switch row {
        case let .section(section, totals):
            paint(section, totals, CGRect(x: 0, y: frame.maxY - 30, width: frame.width, height: 30), layout)
        case let .owner(group, commands, open):
            background(frame, index, isSelected, striped: !group.isAgent)
            paint(group, commands, open, frame, layout, isSelected)
        case let .process(proc, owner, open):
            background(frame, index, isSelected, striped: true)
            paint(proc, owner, open, index, frame, layout, isSelected)
        case let .member(proc, depth, quiet):
            if !isSelected { painter.fill(frame, .detail) }
            background(frame, index, isSelected, striped: false)
            let x = (content.view == .breakdown ? 76 : 54) + CGFloat(depth) * 16
            painter.icon(proc.icon, x: x, midY: frame.midY, height: Self.iconHeight)
            label(proc.name, proc.role, x: x + 31, end: layout.stripX - 8, midY: frame.midY, ink: isSelected ? .onAccent : quiet ? .text2 : .text, isSelected)
            figures(proc, proc, frame.midY, layout, isSelected, showsOk: false)
        case let .facts(group): facts(group, frame)
        case let .subhead(text):
            painter.fill(frame, .detail)
            painter.text(text, x: 56, midY: frame.midY + 2, .tiny, .text3)
        case let .detail(proc, chain):
            painter.fill(frame, .detail)
            var y = frame.minY + 8
            for part in detail(proc, chain) {
                painter.text(part.label, x: 56, midY: y + 6, .tiny, .text3)
                painter.wrapped(part.text, in: CGRect(x: 56, y: y + 13, width: detailWidth, height: part.height), part.face, .text)
                y += part.height + 20
            }
        case let .more(_, hidden): painter.text("Show \(hidden) more", x: 56, midY: frame.midY, .body, hover?.row == index ? .text : .text2)
        case let .category(category, totals, count, share, open):
            background(frame, index, isSelected, striped: true)
            chevron(open, x: 15, midY: frame.midY, isSelected)
            let isWaste = category == .leftovers || category == .quiet
            label(
                category.rawValue, "\(count)", x: 28, end: layout.stripX - 8, midY: frame.midY, ink: isSelected ? .onAccent : isWaste ? .orange : .text,
                isSelected, face: .title
            )
            bar(share, frame.midY, layout, isWaste ? .orange : isSelected ? .onAccent2 : .accent, height: 14)
            figures(totals, nil, frame.midY, layout, isSelected, showsOk: true)
        case let .part(_, part, share, open):
            if !isSelected { painter.fill(frame, .detail) }
            background(frame, index, isSelected, striped: false)
            chevron(open, x: 34, midY: frame.midY, isSelected)
            painter.icon(part.icon, x: 44, midY: frame.midY, height: Self.iconHeight)
            label(part.name, part.count > 1 ? "\(part.count) processes" : nil, x: 75, end: layout.stripX - 8, midY: frame.midY, ink: isSelected ? .onAccent : .text, isSelected)
            bar(share, frame.midY, layout, isSelected ? .onAccent2 : .text3, height: 8)
            figures(part.totals, nil, frame.midY, layout, isSelected, showsOk: false)
        case let .ledger(title, note, bytes):
            painter.fill(CGRect(x: 0, y: frame.minY, width: frame.width, height: 1), .rule)
            label(title, note, x: 28, end: layout.stripX - 8, midY: frame.midY, ink: .text, false)
            if let span = layout.figures.first(where: { $0.column == .memory })?.span {
                painter.text(Format.bytes(bytes), x: span.lowerBound, midY: frame.midY, width: span.upperBound - span.lowerBound - 8, .bodyBold, .text, .right)
            }
        case .empty: painter.text("No matching processes", x: 56, midY: frame.midY, .body, .text2)
        }
    }

    private func background(_ frame: CGRect, _ index: Int, _ isSelected: Bool, striped: Bool) {
        if isSelected { return painter.fill(frame, .accent) }
        if striped, index % 2 == 1 { painter.fill(frame, .stripe) }
        if hover?.row == index { painter.fill(frame, pressed?.hit.row == index ? .press : .hover) }
    }

    private func paint(_ section: Section, _ totals: Totals, _ frame: CGRect, _ layout: TableLayout) {
        painter.fill(frame, .background)
        painter.fill(CGRect(x: 0, y: frame.maxY - 1, width: frame.width, height: 1), .rule)
        painter.text(section.rawValue, x: 28, midY: frame.midY, .bodyBold)
        painter.text("5m", x: layout.stripX + 8, midY: frame.midY, .tiny, .text3)
        painter.text("now", x: layout.stripX + 8, midY: frame.midY, width: CGFloat(Self.samples), .tiny, .text3, .right)
        for (column, span) in layout.figures {
            painter.text(column.text(totals), x: span.lowerBound, midY: frame.midY, width: span.upperBound - span.lowerBound - 8, .small, .text2, .right)
        }
    }

    private func paint(_ proc: Proc, _ owner: Group, _ open: Bool, _ index: Int, _ frame: CGRect, _ layout: TableLayout, _ isSelected: Bool) {
        guard let name = layout.spans[.name], let agent = layout.spans[.agent], let chat = layout.spans[.chat] else { return }
        let midY = frame.midY
        chevron(open, x: 15, midY: midY, isSelected)
        painter.icon(proc.icon, x: 28, midY: midY, height: Self.iconHeight)
        let isIdle = content.metric == .cpu && Level.cpu(proc.cpuPct) == .idle
        label(proc.displayName, proc.place(owner: owner), x: 59, end: name.upperBound - 8, midY: midY, ink: isSelected ? .onAccent : isIdle ? .text2 : .text, isSelected)

        if let hover, hover.row == index, hover.column == .agent || hover.column == .chat, let span = hover.column.flatMap({ layout.spans[$0] }),
           hover.column == .agent || !owner.chatTitle.isEmpty {
            painter.rounded(CGRect(x: span.lowerBound + 1, y: midY - 11, width: span.upperBound - span.lowerBound - 8, height: 22), radius: 5, .press)
        }
        let ownerInk: Ink = isSelected ? .onAccent : owner.isAgent ? .text : .text2
        painter.icon(owner.icon, x: agent.lowerBound + 8, midY: midY, height: 14)
        painter.text(owner.displayName, x: agent.lowerBound + 33, midY: midY, width: agent.upperBound - agent.lowerBound - 41, .body, ownerInk)
        let isOrphan = owner.kind == .orphaned, isShared = proc.containerInUse == true, isQuiet = owner.quietFor(now: content.now) != nil
        if isQuiet { painter.icon("s:moon.zzz.fill", x: chat.upperBound - 28, midY: midY, height: 11) }
        label(
            owner.chatTitle, isOrphan ? isShared ? "in use" : "agent exited" : owner.chat?.workspace, x: chat.lowerBound + 8, end: chat.upperBound - (isQuiet ? 32 : 8), midY: midY, ink: ownerInk,
            isSelected, noteInk: isOrphan && !isShared ? .orange : .text2, keepsNote: true
        )
        strip(cpu: proc.cpuHistory, memory: proc.memoryHistory, midY, layout)
        figures(proc, proc, midY, layout, isSelected, showsOk: true)
    }

    private func paint(_ group: Group, _ commands: [Proc], _ open: Bool, _ frame: CGRect, _ layout: TableLayout, _ isSelected: Bool) {
        let midY = frame.midY
        if group.isAgent, !isSelected, !open { painter.fill(CGRect(x: 0, y: frame.maxY - 1, width: frame.width, height: 1), .rule) }
        chevron(open, x: 15, midY: midY, isSelected)
        painter.icon(group.icon, x: 28, midY: midY, height: Self.iconHeight)
        var end = layout.stripX - 12
        if group.isAgent {
            for command in commands.prefix(4).reversed() {
                end -= 23
                painter.icon(command.icon, x: end, midY: midY, height: Self.iconHeight)
                end -= 3
            }
        } else {
            end -= painter.text(String(group.processCount), x: end - 60, midY: midY, width: 60, .small, isSelected ? .onAccent2 : .text3, .right) + 8
        }
        let titleInk: Ink = isSelected ? .onAccent : .text, noteInk: Ink = isSelected ? .onAccent2 : .text2
        let hasNote = group.kind == .orphaned || group.workspaceNote != nil || group.agent?.branch != nil
        painter.text(group.title, x: 59, midY: group.isAgent && hasNote ? midY - 8 : midY, width: end - 59, group.isAgent ? .title : .body, titleInk)
        if group.kind == .orphaned {
            painter.text("Agent exited, still running", x: 59, midY: midY + 9, width: end - 59, .small, isSelected ? .onAccent2 : .orange)
        } else if group.isAgent, hasNote {
            let width = group.workspaceNote.map { painter.text($0, x: 59, midY: midY + 9, width: end - 59, .small, noteInk) + 6 } ?? 0
            if let quiet = group.quietFor(now: content.now) {
                let titleWidth = min(end - 59, painter.text(group.title, x: 59, midY: midY - 8, width: end - 59, .title, titleInk))
                painter.icon("s:moon.zzz.fill", x: 59 + titleWidth + 6, midY: midY - 8, height: 11)
                painter.text("quiet \(Format.duration(quiet))", x: 59 + titleWidth + 26, midY: midY - 7.5, width: end - 85 - titleWidth, .small, noteInk)
            }
            painter.text(group.agent?.branch ?? "", x: 59 + width, midY: midY + 9, width: end - 59 - width, .monoSmall, isSelected ? .onAccent2 : .text3)
        }
        strip(cpu: group.cpuHistory, memory: group.memoryHistory, midY, layout)
        figures(group, nil, midY, layout, isSelected, showsOk: true, pid: group.agent?.pid)
    }

    /// A name with a quieter note after it. The name gives way first when the note must stay readable, else the note does.
    private func label(
        _ name: String, _ note: String?, x: CGFloat, end: CGFloat, midY: CGFloat, ink: Ink, _ isSelected: Bool, noteInk: Ink = .text2,
        keepsNote: Bool = false, face: Face = .body
    ) {
        let available = end - x
        let share = note == nil ? 1 : keepsNote ? 0.72 : 0.7
        let used = painter.text(name, x: x, midY: midY, width: available * share, face, ink)
        guard let note, used > 0 else { return }
        painter.text(note, x: x + used + 8, midY: midY + 0.5, width: available - used - 8, .small, isSelected ? .onAccent2 : noteInk)
    }

    private func chevron(_ open: Bool, x: CGFloat, midY: CGFloat, _ isSelected: Bool) {
        let points = open
            ? [CGPoint(x: x - 3, y: midY - 1.5), CGPoint(x: x, y: midY + 1.5), CGPoint(x: x + 3, y: midY - 1.5)]
            : [CGPoint(x: x - 1.5, y: midY - 3), CGPoint(x: x + 1.5, y: midY), CGPoint(x: x - 1.5, y: midY + 3)]
        painter.stroke(points, isSelected ? .onAccent2 : .text2, width: 1.4, round: true)
    }

    private func figures(_ row: any Figures, _ proc: Proc?, _ midY: CGFloat, _ layout: TableLayout, _ isSelected: Bool, showsOk: Bool, pid: Int32? = nil) {
        for (column, span) in layout.figures {
            let text: String = switch column {
            case .pid: (proc?.containerId == nil ? proc?.pid ?? pid : nil).map { String($0) } ?? ""
            case .age: proc.map { Format.since($0.startedAt, now: content.now) } ?? ""
            default: column.text(row)
            }
            let level: Level = switch column {
            case .cpu: .cpu(row.cpuPct)
            case .memory: .memory(Double(row.memoryBytes) / Double(content.physicalMemory))
            default: .idle
            }
            let ink: Ink = isSelected ? .onAccent : level == .high ? .high : level == .warn ? .warn : level == .ok && showsOk ? .ok : .text
            painter.text(text, x: span.lowerBound, midY: midY, width: span.upperBound - span.lowerBound - 8, .body, ink, .right)
        }
    }

    /// How heavy the row was at each reading. Neighbouring readings that look the same are drawn as one bar.
    private func strip(cpu: [Double]?, memory: [UInt64]?, _ midY: CGFloat, _ layout: TableLayout) {
        let x = layout.stripX + 8
        painter.fill(CGRect(x: x, y: midY - 7, width: CGFloat(Self.samples), height: 14), .hover)
        let isMemory = content.metric == .memory, physical = Double(content.physicalMemory)
        let bars: [(Level, Int)] = isMemory
            ? (memory ?? []).suffix(Self.samples).map { let share = Double($0) / physical; return bar(.memory(share), share / Level.memoryWarn) }
            : (cpu ?? []).suffix(Self.samples).map { bar(.cpu($0), $0 / Level.cpuWarn) }
        var start = 0
        while start < bars.count {
            var end = start + 1
            while end < bars.count, bars[end] == bars[start] { end += 1 }
            let (level, strength) = bars[start]
            if level != .idle {
                let rect = CGRect(x: x + CGFloat(Self.samples - bars.count + start), y: midY - 7, width: CGFloat(end - start), height: 14)
                painter.fill(rect, level == .high ? .high : level == .warn ? .warn : .ok, alpha: CGFloat(strength) / 10)
            }
            start = end
        }
    }

    /// How much of the whole Mac's use this row is.
    private func bar(_ share: Double, _ midY: CGFloat, _ layout: TableLayout, _ ink: Ink, height: CGFloat) {
        let track = CGRect(x: layout.stripX + 8, y: midY - height / 2, width: CGFloat(Self.samples), height: height)
        painter.fill(track, .hover)
        painter.fill(CGRect(x: track.minX, y: track.minY, width: track.width * CGFloat(min(1, max(0, share))), height: height), ink)
    }

    /// Within green, quiet and busy-but-fine still read differently: the strength runs from 4 to 10 tenths.
    private func bar(_ level: Level, _ share: Double) -> (Level, Int) { (level, level == .ok ? 4 + Int(6 * min(1, share)) : 10) }

    // MARK: Open rows

    private var detailWidth: CGFloat { max(200, bounds.width - 56 - 40) }

    private func detail(_ proc: Proc, _ chain: [Proc]) -> [(label: String, text: String, face: Face, height: CGFloat)] {
        let isContainer = proc.containerId != nil
        var parts: [(String, String, Face)] = [("Started by", chain.map(\.displayName).joined(separator: "  ›  "), .body)]
        if let cwd = proc.cwd { parts.append((isContainer ? "Project folder" : "Folder", Format.path(cwd), .body)) }
        parts.append((isContainer ? "Image" : "Command", proc.command.isEmpty ? proc.name : proc.command, .mono))
        return parts.map { ($0.0, $0.1, $0.2, min(98, Painter.height(ofWrapped: $0.1, width: detailWidth, $0.2))) }
    }

    private func facts(_ group: Group, _ frame: CGRect) {
        painter.fill(frame, .detail)
        guard let agent = group.agent else { return }
        let facts: [(String, String?)] = [
            ("Agent", agent.toolName), ("Model", agent.model), ("Context", agent.contextPct.map { "\(Int($0.rounded()))%" }),
            ("Cost", agent.costUsd.map { "$" + Format.decimal($0, 2) }), ("Running", Format.since(agent.startedAt, now: content.now)),
            ("Folder", group.folder.map(Format.path)),
        ]
        var x: CGFloat = 56
        for case let (label, value?) in facts {
            let width = max(
                painter.text(label, x: x, midY: frame.minY + 13, .tiny, .text3),
                painter.text(value, x: x, midY: frame.minY + 27, width: bounds.width - x - 24, .body)
            )
            x += width + 22
        }
    }
}
