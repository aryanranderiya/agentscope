import Engine
import Foundation

public enum Scope: String, CaseIterable {
    case all = "All", agents = "Agents", apps = "Apps", system = "System"

    func includes(_ owner: Group) -> Bool {
        switch self {
        case .all: true
        case .agents: owner.isAgent
        case .apps: owner.kind == .app
        case .system: !owner.isAgent && owner.kind != .app
        }
    }
}

public enum Selection: Hashable {
    case owner(String)
    case process(Int32)
    case category(Purpose)
    case part(Purpose, String)
}

public enum Section: String, CaseIterable {
    case agents = "Agents", apps = "Apps", background = "Background"

    var scope: Scope {
        switch self {
        case .agents: .agents
        case .apps: .apps
        case .background: .system
        }
    }
}

/// Everything the list needs besides the snapshot.
public struct ListState {
    public var view = ListView.processes
    public var metric = Metric.cpu
    public var sort = Sort(column: .cpu, descending: true)
    public var scope = Scope.all
    /// Only this owner's processes, when set.
    public var ownerId: String?
    public var filter = ""
    public var open: Set<Selection> = []
    public var fullSections: Set<Section> = []

    public init() {}
}

public enum Row {
    case section(Section, Totals)
    case owner(Group, commands: [Proc], open: Bool)
    case facts(Group)
    case subhead(String)
    case member(Proc, depth: Int, quiet: Bool)
    case process(Proc, owner: Group, open: Bool)
    case detail(Proc, chain: [Proc])
    case more(Section, hidden: Int)
    case category(Purpose, Totals, count: Int, share: Double, open: Bool)
    case part(Purpose, Part, share: Double, open: Bool)
    case ledger(title: String, note: String, bytes: UInt64)
    case empty

    public var selection: Selection? {
        switch self {
        case let .owner(group, _, _): .owner(group.id)
        case let .member(proc, _, _), let .process(proc, _, _): .process(proc.pid)
        case let .category(category, _, _, _, _): .category(category)
        case let .part(category, part, _, _): .part(category, part.name)
        default: nil
        }
    }
}

public struct ProcessList {
    public let rows: [Row]
    /// What the process view adds up to; nil in the owner view, whose sections carry their own.
    public let totals: (count: Int, figures: Totals)?

    /// Rows an app or background section shows before "Show more"; agents always show in full.
    static let sectionLimit = 8

    public init(_ snapshot: Snapshot, _ state: ListState) {
        switch state.view {
        case .processes:
            let owned = Self.matching(snapshot, state)
            let byPid = state.open.isEmpty ? [:] : Dictionary(snapshot.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
            rows = owned.isEmpty ? [.empty] : owned.flatMap { proc, owner -> [Row] in
                let open = state.open.contains(.process(proc.pid))
                let row = Row.process(proc, owner: owner, open: open)
                return open ? [row, .detail(proc, chain: Self.ancestry(proc, byPid))] : [row]
            }
            totals = (owned.count, Totals(owned.lazy.map { $0.0 as any Figures }))
        case .owners:
            rows = Self.ownerRows(snapshot, state)
            totals = nil
        case .breakdown:
            rows = Self.breakdownRows(snapshot, state)
            totals = nil
        }
    }

    private static func matching(_ snapshot: Snapshot, _ state: ListState) -> [(Proc, Group)] {
        let owners = Dictionary(snapshot.groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let query = state.filter.trimmingCharacters(in: .whitespaces)
        var owned: [(Proc, Group)] = snapshot.processes.compactMap { proc in
            guard let owner = owners[proc.groupId] else { return nil }
            guard state.ownerId.map({ $0 == owner.id }) ?? state.scope.includes(owner) else { return nil }
            let texts = [proc.name, proc.role, proc.command, proc.cwd, String(proc.pid), owner.title, owner.subtitle, owner.agentName]
            return query.isEmpty || contains(query, in: texts) ? (proc, owner) : nil
        }
        if state.sort.column == .agent || state.sort.column == .chat {
            let text = { (owner: Group) in state.sort.column == .agent ? owner.displayName : owner.chatTitle }
            owned.sort { a, b in
                let left = text(a.1), right = text(b.1)
                if left.isEmpty != right.isEmpty { return right.isEmpty }
                if left != right { return (left.localizedCaseInsensitiveCompare(right) == .orderedAscending) != state.sort.descending }
                return a.1.id == b.1.id ? a.0.cpuPct > b.0.cpuPct : a.1.id < b.1.id
            }
        } else {
            let before = order(state.sort)
            owned.sort { before($0.0, $1.0) }
        }
        return owned
    }

    private static func contains(_ query: String, in texts: [String?]) -> Bool {
        texts.contains { $0?.range(of: query, options: .caseInsensitive) != nil }
    }

    /// Ties fall back to the pid, so equal rows do not swap places on every reading.
    static func order(_ sort: Sort) -> (Proc, Proc) -> Bool {
        { a, b in
            let result: ComparisonResult = switch sort.column {
            case .name: a.displayName.localizedCaseInsensitiveCompare(b.displayName)
            case .pid: compare(a.pid, b.pid)
            case .age: compare(b.startedAt, a.startedAt)
            default: compare(sort.column.value(a), sort.column.value(b))
            }
            if result == .orderedSame { return a.pid < b.pid }
            return (result == .orderedAscending) != sort.descending
        }
    }

    private static func compare<T: Comparable>(_ a: T, _ b: T) -> ComparisonResult {
        a < b ? .orderedAscending : a > b ? .orderedDescending : .orderedSame
    }

    /// What started a process, outermost first, ending with the process itself.
    static func ancestry(_ proc: Proc, _ byPid: [Int32: Proc]) -> [Proc] {
        var chain = [proc], seen: Set = [proc.pid]
        while let parent = byPid[chain[0].ppid], parent.pid > 1, seen.insert(parent.pid).inserted { chain.insert(parent, at: 0) }
        return chain
    }

    // MARK: Where it goes

    /// Every category with its share, then how the total fits in the Mac: macOS compresses what is idle and moves the rest to disk.
    private static func breakdownRows(_ snapshot: Snapshot, _ state: ListState) -> [Row] {
        let breakdown = Breakdown(snapshot, state)
        let all = Totals(snapshot.processes.lazy.map { $0 as any Figures })
        let column = state.sort.column
        let share = { (totals: Totals) in column.value(totals) / max(column.value(all), .leastNonzeroMagnitude) }
        var rows = breakdown.categories.flatMap { category, totals, parts -> [Row] in
            let open = state.open.contains(.category(category))
            let row = Row.category(category, totals, count: parts.reduce(0) { $0 + $1.count }, share: share(totals), open: open)
            guard open else { return [row] }
            return [row] + parts.flatMap { part -> [Row] in
                let open = state.open.contains(.part(category, part.name))
                let line = Row.part(category, part, share: share(part.totals), open: open)
                return open ? [line] + tree(part.processes, state.sort, quiet: false) : [line]
            }
        }
        guard state.metric == .memory else { return rows }
        let memory = snapshot.system.memory
        rows += [
            .ledger(title: "Everything above", note: "what \(Format.integer(snapshot.processes.count)) processes asked for", bytes: all.memoryBytes),
            .ledger(title: "Kept in memory as it is", note: "in active use", bytes: min(memory.appBytes, all.memoryBytes)),
            .ledger(title: "Squeezed or moved to disk", note: "idle, but costs CPU each time it is needed again", bytes: all.memoryBytes - min(memory.appBytes, all.memoryBytes)),
            .ledger(title: "This Mac has", note: "\(Format.bytes(memory.swapUsedBytes)) of swap is on disk", bytes: memory.physicalBytes),
        ]
        return rows
    }

    // MARK: By owner

    private static func ownerRows(_ snapshot: Snapshot, _ state: ListState) -> [Row] {
        let members = Dictionary(grouping: snapshot.processes, by: \.groupId)
        let query = state.filter.trimmingCharacters(in: .whitespaces)
        var rows: [Row] = []
        for section in Section.allCases {
            let owners = snapshot.groups
                .filter { section.scope.includes($0) && (query.isEmpty || contains(query, in: [$0.title, $0.subtitle, $0.folder, $0.activity])) }
                .sorted { a, b in
                    let result = state.sort.column == .name
                        ? a.title.localizedCaseInsensitiveCompare(b.title)
                        : compare(state.sort.column.value(a), state.sort.column.value(b))
                    return result == .orderedSame ? a.id < b.id : (result == .orderedAscending) != state.sort.descending
                }
            guard !owners.isEmpty else { continue }
            let limit = section == .agents || state.fullSections.contains(section) || !query.isEmpty ? owners.count : sectionLimit
            rows.append(.section(section, Totals(owners.lazy.map { $0 as any Figures })))
            for owner in owners.prefix(limit) { rows += ownerRows(owner, members[owner.id] ?? [], state) }
            if owners.count > limit { rows.append(.more(section, hidden: owners.count - limit)) }
        }
        return rows.isEmpty ? [.empty] : rows
    }

    private static func ownerRows(_ owner: Group, _ procs: [Proc], _ state: ListState) -> [Row] {
        let commands = owner.isAgent ? procs.filter(\.isCommand) : []
        let open = state.open.contains(.owner(owner.id))
        var rows = [Row.owner(owner, commands: distinctIcons(commands), open: open)]
        guard open else { return rows }
        guard owner.kind == .agent else { return rows + tree(procs, state.sort, quiet: false) }
        rows.append(.facts(owner))
        let helpers = procs.filter { !$0.isCommand && $0.pid != owner.agent?.pid }
        if !commands.isEmpty { rows += [.subhead("Commands")] + tree(commands, state.sort, quiet: false) }
        if !helpers.isEmpty { rows += [.subhead("Helpers")] + tree(helpers, state.sort, quiet: true) }
        return rows
    }

    /// One command per icon, busiest first.
    private static func distinctIcons(_ commands: [Proc]) -> [Proc] {
        var seen = Set<String>()
        return commands.sorted { $0.cpuPct > $1.cpuPct }.filter { $0.icon != "x" && seen.insert($0.icon).inserted }
    }

    /// Parents before children, siblings in the list's sort.
    static func tree(_ procs: [Proc], _ sort: Sort, quiet: Bool) -> [Row] {
        let pids = Set(procs.map(\.pid))
        let isRoot = { (proc: Proc) in !pids.contains(proc.ppid) || proc.ppid == proc.pid }
        let children = Dictionary(grouping: procs.filter { !isRoot($0) }, by: \.ppid)
        let before = order(sort)
        var rows: [Row] = []
        func visit(_ proc: Proc, _ depth: Int) {
            rows.append(.member(proc, depth: depth, quiet: quiet))
            for child in (children[proc.pid] ?? []).sorted(by: before) { visit(child, depth + 1) }
        }
        for root in procs.filter(isRoot).sorted(by: before) { visit(root, 0) }
        return rows
    }
}

public extension Group {
    var isAgent: Bool { kind == .agent || kind == .orphaned }

    /// The agent's product or the app; an exited agent keeps its name.
    var displayName: String { agentName ?? title }

    /// The Conductor chat, or for an agent outside Conductor where it runs; empty for apps and the system.
    var chatTitle: String {
        guard let agentName else { return "" }
        return chat?.title ?? title.replacingOccurrences(of: "\(agentName) in ", with: "")
    }

    /// The workspace beside a title, unless the title already says it.
    var workspaceNote: String? {
        guard let workspace = agent?.workspace, !title.hasSuffix(" in \(workspace)") else { return nil }
        return workspace
    }
}

public extension Proc {
    var displayName: String { role ?? name }

    /// The last two folders of where it runs, or a container's image; nil when that says little (an app, the system, the home folder).
    func place(owner: Group) -> String? {
        if containerId != nil { return command.split(separator: "@").first.map(String.init) }
        guard owner.kind != .app, let path = cwd.map(Format.path), path.hasPrefix("~/"), !path.hasPrefix("~/Library/") else { return nil }
        return path.split(separator: "/").suffix(2).joined(separator: "/")
    }
}
