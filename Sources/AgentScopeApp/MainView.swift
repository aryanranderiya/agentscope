import AppKit
import Engine
import ProcessList

/// Holds what the user has chosen and the latest reading, and keeps the toolbar, list and footer showing both.
final class MainView: NSView, TableViewDelegate, NSSearchFieldDelegate {
    let toolbar = WindowToolbar()
    let filterBar = FilterBar()
    let table: TableView
    let footer: FooterView
    private(set) var state = ListState()
    private var snapshot: Snapshot?
    private var problem: String?
    private(set) var readings = 0
    private var selection: Selection? { didSet { table.selection = selection } }
    /// Nothing is drawn while the window cannot be seen.
    private var isVisible = true

    init() {
        let icons = Icons()
        table = TableView(painter: Painter(icons: icons))
        footer = FooterView(painter: Painter(icons: icons))
        super.init(frame: .zero)
        [table, footer].forEach(addSubview)
        table.delegate = self
        toolbar.search.searchField.delegate = self
        filterBar.loadViewIfNeeded()
        (toolbar.metric.target, toolbar.metric.action) = (self, #selector(chooseMetric))
        (toolbar.list.target, toolbar.list.action) = (self, #selector(chooseList))
        (filterBar.scope.target, filterBar.scope.action) = (self, #selector(chooseScope))
        (filterBar.owner.target, filterBar.owner.action) = (self, #selector(clearOwner))
        table.show(.init(rows: []))
        updateToolbar(nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        footer.frame = NSRect(x: 0, y: bounds.height - FooterView.height, width: bounds.width, height: FooterView.height)
        table.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - FooterView.height))
    }

    // MARK: Readings

    func receive(_ result: Result<Snapshot, Error>) {
        switch result {
        case let .success(snapshot):
            self.snapshot = snapshot
            problem = nil
            readings += 1
        case let .failure(error):
            problem = "No new readings: \(error)"
        }
        refresh()
    }

    func setVisible(_ visible: Bool) {
        isVisible = visible
        refresh()
    }

    func change(_ edit: (inout ListState) -> Void) {
        edit(&state)
        refresh()
    }

    private func refresh() {
        guard isVisible else { return }
        guard let snapshot else {
            if let problem { table.show(.init(problem: problem)) }
            return
        }
        let list = ProcessList(snapshot, state)
        table.show(.init(
            rows: list.rows, view: state.view, metric: state.metric, sort: state.sort, now: snapshot.takenAt,
            physicalMemory: snapshot.system.memory.physicalBytes, problem: problem
        ))
        footer.content = (snapshot.system, state.metric)
        updateToolbar(list.totals)
    }

    private func updateToolbar(_ totals: (count: Int, figures: Totals)?) {
        toolbar.metric.selectedIndex = Metric.allCases.firstIndex(of: state.metric)!
        toolbar.list.selectedIndex = ListView.allCases.firstIndex(of: state.view)!
        filterBar.isHidden = state.view != .processes
        filterBar.scope.selectedSegment = state.ownerId == nil ? Scope.allCases.firstIndex(of: state.scope)! : -1
        filterBar.owner.isHidden = state.ownerId == nil
        let owner = snapshot?.groups.first { $0.id == state.ownerId }
        filterBar.owner.title = owner?.title ?? "Owner has exited"
        filterBar.owner.toolTip = "\(filterBar.owner.title)\nClick to show every process again"
        filterBar.totals.stringValue = totals.map {
            "\(Format.integer($0.count)) processes, \(Format.decimal($0.figures.cpuPct, 1))% CPU, \(Format.bytes($0.figures.memoryBytes))"
        } ?? ""
        let agents = snapshot?.groups.filter { $0.kind == .agent }.count
        window?.subtitle = agents.map { $0 == 1 ? "1 agent" : "\($0) agents" } ?? "Reading processes"
    }

    func ownerId(of selection: Selection) -> String? {
        switch selection {
        case let .owner(id): id
        case let .process(pid): snapshot?.processes.first { $0.pid == pid }?.groupId
        case .category, .part: nil
        }
    }

    // MARK: Toolbar

    @objc private func chooseMetric() {
        change {
            $0.metric = Metric.allCases[toolbar.metric.selectedIndex]
            $0.sort = .standard(for: $0.metric, in: $0.view)
        }
        table.scrollToTop()
    }

    @objc private func chooseList() {
        selection = nil
        change {
            $0.view = ListView.allCases[toolbar.list.selectedIndex]
            $0.sort = .standard(for: $0.metric, in: $0.view)
        }
        table.scrollToTop()
    }

    @objc private func chooseScope() {
        change {
            $0.scope = Scope.allCases[filterBar.scope.selectedSegment]
            $0.ownerId = nil
        }
        table.scrollToTop()
    }

    @objc private func clearOwner() {
        change { $0.ownerId = nil }
        table.scrollToTop()
    }

    func controlTextDidChange(_ notification: Notification) {
        change { $0.filter = toolbar.search.searchField.stringValue }
        table.scrollToTop()
    }

    @objc func performFindPanelAction(_ sender: Any?) { toolbar.search.beginSearchInteraction() }

    // MARK: List

    func tableDidSelect(_ selection: Selection?) { self.selection = selection }

    func tableDidToggle(_ selection: Selection) {
        change { if $0.open.remove(selection) == nil { $0.open.insert(selection) } }
    }

    func tableDidOpenOwner(_ id: String) {
        selection = nil
        change {
            $0.ownerId = id
            if $0.view != .processes { $0.sort = .standard(for: $0.metric, in: .processes) }
            $0.view = .processes
        }
        table.scrollToTop()
    }

    func tableDidExpand(_ section: Section) { change { $0.fullSections.insert(section) } }
    func tableDidSort(by column: Column) { change { $0.sort = $0.sort.toggled(column) } }
    func tableDidReveal(_ folder: String) { Actions.reveal(folder) }

    func tableDidCopy() {
        guard case let .process(pid) = selection, let proc = snapshot?.processes.first(where: { $0.pid == pid }) else { return NSSound.beep() }
        Actions.copy(proc.command.isEmpty ? proc.name : proc.command)
    }

    func tableMenu(for selection: Selection) -> NSMenu? {
        guard let snapshot else { return nil }
        let showOwner: (String) -> Void = { [weak self] in self?.tableDidOpenOwner($0) }
        switch selection {
        case let .process(pid):
            guard let proc = snapshot.processes.first(where: { $0.pid == pid }) else { return nil }
            return Actions.menu(for: proc, owner: snapshot.groups.first { $0.id == proc.groupId }, showOwner: showOwner)
        case let .owner(id):
            guard let owner = snapshot.groups.first(where: { $0.id == id }) else { return nil }
            return Actions.menu(for: owner, processes: snapshot.processes.filter { $0.groupId == id }, showOwner: showOwner)
        case .category, .part:
            let processes = table.content.rows.lazy.compactMap { row -> [Proc]? in
                switch row {
                case let .category(purpose, _, _, _, _) where selection == .category(purpose): Breakdown.processes(of: purpose, in: snapshot)
                case let .part(purpose, part, _, _) where selection == .part(purpose, part.name): part.processes
                default: nil
                }
            }.first
            return processes.flatMap { Actions.menu(forAll: $0, owners: snapshot.groups, showOwner: showOwner) }
        }
    }
}
