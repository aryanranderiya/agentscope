import AppKit
import Engine
import ProcessList

protocol TableViewDelegate: AnyObject {
    func tableDidSelect(_ selection: Selection?)
    func tableDidToggle(_ selection: Selection)
    func tableDidOpenOwner(_ id: String)
    func tableDidExpand(_ section: Section)
    func tableDidSort(by column: Column)
    func tableMenu(for selection: Selection) -> NSMenu?
    func tableDidReveal(_ folder: String)
    func tableDidCopy()
}

/// The list: a header and as many rows as fit, whatever the number of processes.
final class TableView: SurfaceView {
    struct Content {
        var rows: [Row] = []
        var view = ListView.processes
        var metric = Metric.cpu
        var sort = Sort(column: .cpu, descending: true)
        var now = 0.0
        var physicalMemory: UInt64 = 1
        /// Shown over the list when readings have stopped.
        var problem: String?
    }

    struct Hit: Equatable {
        var row: Int
        var column: Column?
    }

    static let headerHeight: CGFloat = 28
    weak var delegate: TableViewDelegate?
    private(set) var content = Content()
    var selection: Selection? { didSet { if selection != oldValue { needsDisplay = true } } }

    /// Where each row starts, and after the last one where the list ends.
    private(set) var tops: [CGFloat] = [0]
    private(set) var offset: CGFloat = 0
    private(set) var hover: Hit?
    private(set) var pressed: (selection: Selection?, hit: Hit)?
    private var thumbDrag: (startY: CGFloat, startOffset: CGFloat)?
    private var toolTipSignature: [CGFloat] = []

    func show(_ content: Content) {
        self.content = content
        measure()
        needsDisplay = true
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        measure()
    }

    private func measure() {
        var y: CGFloat = 0
        tops = [0]
        tops.reserveCapacity(content.rows.count + 1)
        for (index, row) in content.rows.enumerated() {
            y += height(of: row, isFirst: index == 0)
            tops.append(y)
        }
        scroll(to: offset)
    }

    // MARK: Geometry

    var viewport: CGRect { CGRect(x: 0, y: Self.headerHeight, width: bounds.width, height: max(0, bounds.height - Self.headerHeight)) }
    private var contentHeight: CGFloat { tops.last! + 12 }

    var visibleRows: Range<Int> {
        guard !content.rows.isEmpty else { return 0..<0 }
        let first = firstRow(endingAfter: offset)
        var last = first
        while last < content.rows.count, tops[last] < offset + viewport.height { last += 1 }
        return first..<last
    }

    private func firstRow(endingAfter y: CGFloat) -> Int {
        var low = 0, high = content.rows.count - 1
        while low < high {
            let middle = (low + high) / 2
            if tops[middle + 1] > y { high = middle } else { low = middle + 1 }
        }
        return low
    }

    func frame(ofRow index: Int) -> CGRect {
        CGRect(x: 0, y: viewport.minY + tops[index] - offset, width: bounds.width, height: tops[index + 1] - tops[index])
    }

    private func scroll(to y: CGFloat) {
        let clamped = min(max(0, y), max(0, contentHeight - viewport.height))
        guard clamped != offset else { return }
        offset = clamped
        needsDisplay = true
    }

    func reveal(_ selection: Selection) {
        guard let index = content.rows.firstIndex(where: { $0.selection == selection }) else { return }
        let sticky: CGFloat = content.view == .owners ? 30 : 0
        if tops[index] - sticky < offset { scroll(to: tops[index] - sticky) } else if tops[index + 1] > offset + viewport.height { scroll(to: tops[index + 1] - viewport.height) }
    }

    func scrollToTop() { scroll(to: 0) }
    func scrollPages(_ pages: CGFloat) { scroll(to: offset + pages * (viewport.height - 30)) }

    private var thumb: CGRect? {
        let track = viewport.insetBy(dx: 0, dy: 3)
        guard contentHeight > viewport.height, track.height > 40 else { return nil }
        let length = max(30, track.height * viewport.height / contentHeight)
        let progress = offset / (contentHeight - viewport.height)
        return CGRect(x: bounds.width - 9, y: track.minY + (track.height - length) * progress, width: 6, height: length)
    }

    // MARK: Painting

    override func paint() {
        painter.fill(bounds, .background)
        paintRows()
        if let thumb { painter.rounded(thumb, radius: 3, .text3) }
        paintHeader()
        if let problem = content.problem { paintBanner(problem) }
        updateToolTips()
    }

    private func paintBanner(_ text: String) {
        let height = Painter.height(ofWrapped: text, width: min(560, bounds.width - 80), .body)
        let box = CGRect(x: (bounds.width - min(584, bounds.width - 56)) / 2, y: bounds.height - height - 28, width: min(584, bounds.width - 56), height: height + 14)
        painter.rounded(box, radius: 6, .high)
        painter.wrapped(text, in: box.insetBy(dx: 12, dy: 7), .body, .onAccent)
    }

    // MARK: Mouse

    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    private func hit(_ event: NSEvent) -> Hit? {
        let point = convert(event.locationInWindow, from: nil)
        guard viewport.contains(point), !content.rows.isEmpty else { return nil }
        if let sticky = stickySection, point.y < viewport.minY + 30 { return Hit(row: sticky, column: nil) }
        let y = point.y - viewport.minY + offset
        guard y < tops.last! else { return nil }
        return Hit(row: firstRow(endingAfter: y), column: layout.column(at: point.x))
    }

    override func mouseMoved(with event: NSEvent) { setHover(hit(event)) }
    override func mouseExited(with event: NSEvent) { setHover(nil) }

    private func setHover(_ hit: Hit?) {
        guard hit != hover else { return }
        hover = hit
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        scroll(to: offset - (event.hasPreciseScrollingDeltas ? event.scrollingDeltaY : event.scrollingDeltaY * 30))
        setHover(hit(event))
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        let point = convert(event.locationInWindow, from: nil)
        if let thumb, point.x > bounds.width - 12, viewport.contains(point) {
            if !thumb.insetBy(dx: -4, dy: 0).contains(point) { drag(to: point.y - thumb.height / 2 - viewport.minY - 3, length: thumb.height) }
            thumbDrag = (point.y, offset)
            return
        }
        if point.y < Self.headerHeight {
            if let column = layout.column(at: point.x), column != .pid { delegate?.tableDidSort(by: column) }
            return
        }
        guard let hit = hit(event) else { return }
        let target = content.rows[hit.row].selection
        pressed = (target, hit)
        if let target { delegate?.tableDidSelect(target) }
        needsDisplay = true
    }

    private func drag(to top: CGFloat, length: CGFloat) {
        scroll(to: top / (viewport.height - 6 - length) * (contentHeight - viewport.height))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let thumbDrag, let thumb else { return }
        let moved = convert(event.locationInWindow, from: nil).y - thumbDrag.startY
        scroll(to: thumbDrag.startOffset + moved / (viewport.height - 6 - thumb.height) * (contentHeight - viewport.height))
    }

    /// Acts on the row that was pressed: a new reading may have moved another one under the pointer since.
    override func mouseUp(with event: NSEvent) {
        defer {
            pressed = nil
            thumbDrag = nil
            needsDisplay = true
        }
        guard let pressed, let released = hit(event) else { return }
        guard let target = pressed.selection else {
            guard released == pressed.hit else { return }
            switch content.rows[released.row] {
            case let .more(section, _): delegate?.tableDidExpand(section)
            case let .facts(owner): if let folder = owner.folder { delegate?.tableDidReveal(folder) }
            case let .detail(proc, _): if let folder = proc.cwd { delegate?.tableDidReveal(folder) }
            default: break
            }
            return
        }
        guard released.row == pressed.hit.row else { return }
        let ownerCell = pressed.hit.column == .agent || pressed.hit.column == .chat
        if ownerCell, let owner = content.rows.lazy.compactMap({ row -> Group? in
            if case let .process(proc, owner, _) = row, .process(proc.pid) == target { owner } else { nil }
        }).first {
            delegate?.tableDidOpenOwner(owner.id)
        } else if !isMember(target) {
            delegate?.tableDidToggle(target)
        }
    }

    /// Processes listed under an owner or a part have nothing to open.
    private func isMember(_ target: Selection) -> Bool {
        if case .process = target { content.view != .processes } else { false }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let hit = hit(event), let target = content.rows[hit.row].selection else { return nil }
        delegate?.tableDidSelect(target)
        return delegate?.tableMenu(for: target)
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .downArrow: moveSelection(1)
        case .upArrow: moveSelection(-1)
        case .pageDown: scrollPages(1)
        case .pageUp: scrollPages(-1)
        case .home: scroll(to: 0)
        case .end: scroll(to: contentHeight)
        case .rightArrow, .leftArrow:
            guard let selection, !isMember(selection), isOpen(selection) != (event.specialKey == .rightArrow) else { return }
            delegate?.tableDidToggle(selection)
        default:
            if event.keyCode == 53 { delegate?.tableDidSelect(nil) } else { super.keyDown(with: event) }
        }
    }

    private func isOpen(_ selection: Selection) -> Bool {
        content.rows.contains { row in
            switch row {
            case let .owner(group, _, open): open && selection == .owner(group.id)
            case let .process(proc, _, open): open && selection == .process(proc.pid)
            case let .category(category, _, _, _, open): open && selection == .category(category)
            case let .part(category, part, _, open): open && selection == .part(category, part.name)
            default: false
            }
        }
    }

    private func moveSelection(_ step: Int) {
        let targets = content.rows.compactMap(\.selection)
        guard !targets.isEmpty else { return }
        let current = selection.flatMap { targets.firstIndex(of: $0) }
        let next = targets[min(max(0, current.map { $0 + step } ?? 0), targets.count - 1)]
        delegate?.tableDidSelect(next)
        reveal(next)
    }

    @objc func copy(_ sender: Any?) { delegate?.tableDidCopy() }

    // MARK: Tooltips and VoiceOver

    /// Tooltips belong to places on screen, so they are only reset when the places move, not on every reading.
    private func updateToolTips() {
        let frames = visibleRows.map { frame(ofRow: $0) }
        let signature = frames.map(\.minY) + [bounds.width, CGFloat(content.view == .processes ? 1 : 0)]
        guard signature != toolTipSignature else { return }
        toolTipSignature = signature
        removeAllToolTips()
        for frame in frames {
            for column in [Column.name, .agent, .chat] {
                guard let span = layout.spans[column] else { continue }
                addToolTip(CGRect(x: span.lowerBound, y: frame.minY, width: span.upperBound - span.lowerBound, height: frame.height).intersection(viewport), owner: self, userData: nil)
            }
        }
    }

    @objc func view(_ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData: UnsafeMutableRawPointer?) -> String {
        let y = point.y - viewport.minY + offset
        guard viewport.contains(point), !content.rows.isEmpty, y < tops.last! else { return "" }
        switch (content.rows[firstRow(endingAfter: y)], layout.column(at: point.x)) {
        case let (.process(_, owner, _), .agent): return owner.displayName
        case let (.process(_, owner, _), .chat): return [owner.chatTitle, owner.agent?.branch ?? (owner.kind == .orphaned ? owner.subtitle : nil)].compactMap { $0 }.joined(separator: "\n")
        case let (.process(proc, _, _), _), let (.member(proc, _, _), _): return proc.command.isEmpty ? proc.name : proc.command
        case let (.owner(group, _, _), _): return [group.title, group.subtitle, group.activity].compactMap { $0 }.joined(separator: "\n")
        case let (.part(_, part, _, _), _): return part.name
        default: return ""
        }
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .table }
    override func accessibilityLabel() -> String? { content.view.rawValue }
    override func accessibilityRows() -> [Any]? { accessibilityVisibleRows() }
    override func accessibilityChildren() -> [Any]? { accessibilityVisibleRows() }

    override func accessibilityVisibleRows() -> [Any]? {
        visibleRows.compactMap { index in
            guard let label = spoken(content.rows[index]) else { return nil }
            let row = RowElement()
            row.setAccessibilityParent(self)
            row.setAccessibilityLabel(label)
            row.setAccessibilityIndex(index)
            let target = content.rows[index].selection
            row.setAccessibilitySelected(target != nil && target == selection)
            row.setAccessibilityFrame(window?.convertToScreen(convert(frame(ofRow: index), to: nil)) ?? .zero)
            row.press = { [weak self] in
                guard let self, let target, !isMember(target) else { return false }
                delegate?.tableDidToggle(target)
                return true
            }
            return row
        }
    }

    private func spoken(_ row: Row) -> String? {
        let figures = { (row: any Figures) in "\(Column.cpu.text(row)) percent CPU, \(Column.memory.text(row))" }
        switch row {
        case let .process(proc, owner, _):
            return [proc.displayName, "started by \(owner.displayName)", owner.chatTitle, figures(proc)].filter { !$0.isEmpty }.joined(separator: ", ")
        case let .member(proc, _, _): return "\(proc.displayName), \(figures(proc))"
        case let .owner(group, _, _): return "\(group.title), \(figures(group))"
        case let .section(section, totals): return "\(section.rawValue), \(figures(totals))"
        case let .detail(proc, chain): return "Started by \(chain.map(\.displayName).joined(separator: ", ")). \(proc.command)"
        case let .more(section, hidden): return "Show \(hidden) more \(section.rawValue)"
        case let .facts(group): return group.folder
        case let .subhead(text): return text
        case let .category(category, totals, _, _, _): return "\(category.rawValue), \(figures(totals))"
        case let .part(_, part, _, _): return "\(part.name), \(part.count) processes, \(figures(part.totals))"
        case let .ledger(title, note, bytes): return "\(title), \(Format.bytes(bytes)), \(note)"
        case .empty: return "No matching processes"
        }
    }
}

private final class RowElement: NSAccessibilityElement {
    var press: () -> Bool = { false }

    override init() {
        super.init()
        setAccessibilityRole(.row)
    }

    override func accessibilityPerformPress() -> Bool { press() }
}
