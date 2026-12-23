import Engine
import Foundation

/// What a process is there for. Every process belongs to exactly one, so the categories add up to the whole Mac.
public enum Purpose: String, CaseIterable {
    case leftovers = "Left behind by finished chats"
    case quiet = "Quiet chats"
    case agents = "Agent chats"
    case helpers = "Agent helpers and MCP servers"
    case commands = "Commands agents are running"
    case simulator = "iPhone Simulator"
    case containers = "Containers and OrbStack"
    case browsers = "Browsers"
    case apps = "Other apps"
    case macOS = "macOS and background jobs"

    private static let browserNames: Set<String> = ["Dia", "Helium", "ego lite", "Google Chrome", "Safari", "Arc", "Firefox", "Brave Browser", "Microsoft Edge", "Zen"]

    static func of(_ proc: Proc, owner: Group, now: Double) -> Purpose {
        if proc.containerInUse == true { return .containers }
        if owner.kind == .orphaned { return .leftovers }
        if owner.quietFor(now: now) != nil { return .quiet }
        if owner.kind == .simulator { return .simulator }
        if proc.containerId != nil || owner.title == "OrbStack" { return .containers }
        switch owner.kind {
        case .agent: return proc.pid == owner.agent?.pid ? .agents : proc.isCommand ? .commands : .helpers
        case .app: return browserNames.contains(owner.title) ? .browsers : .apps
        case .orphaned, .simulator, .terminal, .system, .other: return .macOS
        }
    }
}

/// One line inside a category: a chat, an app, or every copy of the same helper.
public struct Part {
    public let name: String
    public let icon: String
    public let totals: Totals
    public let processes: [Proc]
    public var count: Int { processes.count }
}

/// Where all of the Mac's memory and CPU goes, in categories that add up.
public struct Breakdown {
    let categories: [(category: Purpose, totals: Totals, parts: [Part])]

    init(_ snapshot: Snapshot, _ state: ListState) {
        let owners = Dictionary(snapshot.groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let byPid = Dictionary(snapshot.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var members: [Purpose: [String: [Proc]]] = [:]
        var icons: [String: String] = [:]
        for proc in snapshot.processes {
            guard let owner = owners[proc.groupId] else { continue }
            let category = Purpose.of(proc, owner: owner, now: snapshot.takenAt)
            let (name, icon) = Self.part(proc, owner, category, byPid)
            members[category, default: [:]][name, default: []].append(proc)
            if icons[name] == nil || proc.pid == owner.agent?.pid { icons[name] = icon }
        }
        let heavier = { (a: Totals, b: Totals) in state.sort.column.value(a) > state.sort.column.value(b) }
        categories = members.map { category, parts in
            let rows = parts.map { Part(name: $0.key, icon: icons[$0.key] ?? "x", totals: Totals($0.value.lazy.map { $0 as any Figures }), processes: $0.value) }
            return (category, Totals(parts.values.joined().lazy.map { $0 as any Figures }), rows.sorted { heavier($0.totals, $1.totals) })
        }.sorted { heavier($0.1, $1.1) }
    }

    public static func processes(of purpose: Purpose, in snapshot: Snapshot) -> [Proc] {
        let owners = Dictionary(snapshot.groups.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return snapshot.processes.filter { proc in owners[proc.groupId].map { Purpose.of(proc, owner: $0, now: snapshot.takenAt) == purpose } ?? false }
    }

    private static func part(_ proc: Proc, _ owner: Group, _ category: Purpose, _ byPid: [Int32: Proc]) -> (String, String) {
        switch category {
        case .helpers: helper(proc, agent: owner.agent?.pid, byPid)
        case .commands: (proc.displayName, proc.icon)
        case .containers: (proc.name, proc.icon)
        case .macOS where owner.kind == .system: (proc.displayName, proc.icon)
        default: (owner.title, owner.icon)
        }
    }

    /// A helper starts through launchers (npx, uvx, sh), so the whole chain under the agent is named after the server it ends up running.
    private static func helper(_ proc: Proc, agent: Int32?, _ byPid: [Int32: Proc]) -> (String, String) {
        var chain = [proc], seen: Set = [proc.pid]
        while let parent = byPid[chain.last!.ppid], parent.pid != agent, parent.groupId == proc.groupId, seen.insert(parent.pid).inserted { chain.append(parent) }
        let root = chain.last!
        let words = root.command.split(whereSeparator: { " \"'()=".contains($0) }).map { $0.split(separator: "/").last.map(String.init) ?? "" }
        if let server = words.first(where: { $0.lowercased().contains("mcp") && $0.lowercased() != "mcp" && $0 != "--mcp" }) {
            return (server.split(separator: "@").first.map(String.init) ?? server, "r:node")
        }
        if let index = words.firstIndex(where: { $0 == "mcp" || $0 == "--mcp" }), index > 0 {
            let named = words[..<index].last { !$0.hasPrefix("-") && $0 != "exec" && $0 != "serve" } ?? root.displayName
            return ((named as NSString).deletingPathExtension, root.icon)
        }
        return (root.displayName, root.icon)
    }
}
