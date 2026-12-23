import Foundation
import SamplerCore

struct GroupSeed {
    var id: String
    var kind: GroupKind
    var title: String
    var subtitle: String?
    var icon: String
    var agent: AgentInfo?
    var folder: String?
}

/// Decides who is responsible for each process.
///
/// Order: the nearest agent ancestor; the installed app it belongs to; an agent named in the process's environment (detached work);
/// a session that has exited (orphaned work); the nearest app ancestor; the system; else the
/// launchd job that started it.
struct Attribution {
    private(set) var groupId: [Int32: String] = [:]
    /// Processes an agent ran through its shell tool: its actual work, as opposed to MCP or language servers.
    private(set) var isCommand: Set<Int32> = []
    private(set) var groups: [GroupSeed] = []

    private let byPid: [Int32: RawProcess]
    private let classifications: [Int32: Classification]
    private var seeds: [String: GroupSeed] = [:]
    private var order: [String] = []
    /// Live agent process for each session id, so detached work joins its agent instead of looking orphaned.
    private var agentBySession: [String: Int32] = [:]

    init(sample: RawSample, classifications: [Int32: Classification], conductor: ConductorStore, git: GitInfo, myUid: UInt32) {
        byPid = Dictionary(sample.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        self.classifications = classifications
        for process in sample.processes where classifications[process.pid]?.agentTool != nil {
            if let session = Self.sessionId(process) { agentBySession[session] = process.pid }
        }
        for process in sample.processes {
            groupId[process.pid] = assign(process, conductor: conductor, git: git, myUid: myUid)
        }
        groups = order.compactMap { seeds[$0] }
    }

    private mutating func assign(_ process: RawProcess, conductor: ConductorStore, git: GitInfo, myUid: UInt32) -> String {
        if let nearest = nearestAncestor(of: process.pid, where: { classifications[$0]?.agentTool != nil }) {
            let agentPid = outermostSameTool(nearest)
            if agentPid != process.pid, !Self.shells.contains(process.name), ranThroughShell(process.pid, below: agentPid) {
                isCommand.insert(process.pid)
            }
            return agentGroup(pid: agentPid, conductor: conductor, git: git)
        }
        // An installed app an agent happened to open is yours, not the agent's work, though it inherited the agent's environment.
        if let app = installedApp(of: process.pid) { return appGroup(app) }
        let detachedFrom = process.env["CLAUDE_PID"].flatMap(Int32.init).flatMap { classifications[$0]?.agentTool != nil ? $0 : nil }
            ?? Self.sessionId(process).flatMap { agentBySession[$0] }
        if let agentPid = detachedFrom {
            if !Self.shells.contains(process.name) { isCommand.insert(process.pid) }
            return agentGroup(pid: agentPid, conductor: conductor, git: git)
        }
        if process.uid == myUid, let orphan = orphanGroup(process, conductor: conductor, git: git) {
            return orphan
        }
        if let appPid = nearestAncestor(of: process.pid, where: { classifications[$0]?.icon.hasPrefix("a:") == true }),
           let bundle = classifications[appPid]?.icon.dropFirst(2) {
            return appGroup(String(bundle))
        }
        if process.uid != myUid {
            remember(GroupSeed(id: "system", kind: .system, title: "System", subtitle: "Processes owned by macOS", icon: "a:/System/Applications/System Settings.app"))
            return "system"
        }
        let root = launchRoot(of: process.pid)
        let rootProcess = byPid[root]
        let label = rootProcess.map { classifications[$0.pid].map { $0.role ?? $0.label } ?? $0.name } ?? process.name
        let id = "job:\(root)"
        remember(GroupSeed(id: id, kind: .other, title: label, icon: classifications[root]?.icon ?? "x", folder: rootProcess?.cwd))
        return id
    }

    private mutating func appGroup(_ bundle: String) -> String {
        let id = "app:\(bundle)"
        let name = ((bundle as NSString).lastPathComponent as NSString).deletingPathExtension
        remember(GroupSeed(id: id, kind: .app, title: name, icon: "a:\(bundle)"))
        return id
    }

    private func installedApp(of pid: Int32) -> String? {
        let owner = nearestAncestor(of: pid) { classifications[$0]?.icon.hasPrefix("a:/Applications/") == true }
        return owner.flatMap { classifications[$0]?.icon.dropFirst(2) }.map(String.init)
    }

    private mutating func agentGroup(pid: Int32, conductor: ConductorStore, git: GitInfo) -> String {
        let id = "agent:\(pid)"
        if seeds[id] != nil { return id }
        let process = byPid[pid]!
        let tool = classifications[pid]?.agentTool ?? "agent"
        let session = Self.sessionId(process).flatMap(conductor.session)
        let folder = session?.workspacePath ?? process.env["CONDUCTOR_WORKSPACE_PATH"] ?? process.cwd
        let repo = folder.flatMap(git.repo)
        let workspace = session?.directoryName ?? process.env["CONDUCTOR_WORKSPACE_NAME"] ?? folder.map(Self.folderName)
        let info = AgentInfo(
            tool: tool, toolName: Classifier.toolNames[tool] ?? tool, pid: pid, sessionTitle: session?.title, status: session?.status, model: session?.model,
            costUsd: session?.costUsd, contextPct: session?.contextPct, workspace: workspace,
            branch: session?.branch ?? repo?.branch, startedAt: process.startedAtSec
        )
        remember(GroupSeed(
            id: id, kind: .agent, title: session?.title ?? "\(Classifier.toolNames[tool] ?? tool) in \(workspace ?? "?")",
            subtitle: [workspace, info.branch].compactMap { $0 }.joined(separator: " · "),
            icon: classifications[pid]?.icon ?? "x", agent: info, folder: folder
        ))
        return id
    }

    /// Work an agent session started that outlived the agent process.
    private mutating func orphanGroup(_ process: RawProcess, conductor: ConductorStore, git: GitInfo) -> String? {
        guard let sessionId = Self.sessionId(process) else { return nil }
        let id = "orphan:\(sessionId)"
        if seeds[id] != nil { return id }
        let session = conductor.session(id: sessionId)
        let workspace = session?.directoryName ?? process.env["CONDUCTOR_WORKSPACE_NAME"]
        remember(GroupSeed(
            id: id, kind: .orphaned, title: session?.title ?? workspace ?? process.cwd.map(Self.folderName) ?? "Exited agent",
            subtitle: "Agent exited, still running", icon: "r:claude-code",
            folder: session?.workspacePath ?? process.env["CONDUCTOR_WORKSPACE_PATH"] ?? process.cwd
        ))
        return id
    }

    static let shells: Set<String> = ["zsh", "bash", "sh", "fish", "dash", "nu", "-zsh", "-bash"]

    private func ranThroughShell(_ pid: Int32, below agentPid: Int32) -> Bool {
        var current = byPid[pid]?.ppid
        while let ancestor = current, ancestor != agentPid, ancestor > 1 {
            if let name = byPid[ancestor]?.name, Self.shells.contains(name) { return true }
            current = byPid[ancestor]?.ppid
        }
        return false
    }

    static func sessionId(_ process: RawProcess) -> String? {
        process.env["CONDUCTOR_SESSION_ID"] ?? process.env["CLAUDE_CODE_SESSION_ID"]
    }

    static func folderName(_ path: String) -> String {
        path == NSHomeDirectory() ? "~" : (path as NSString).lastPathComponent
    }

    private mutating func remember(_ seed: GroupSeed) {
        if seeds[seed.id] == nil { order.append(seed.id) }
        seeds[seed.id] = seed
    }

    private func nearestAncestor(of pid: Int32, where matches: (Int32) -> Bool) -> Int32? {
        var current: Int32? = pid
        var hops = 0
        while let pid = current, pid > 1, hops < 64 {
            if matches(pid) { return pid }
            current = byPid[pid]?.ppid
            hops += 1
        }
        return nil
    }

    /// An agent CLI that runs itself as parent and child (OpenCode does) is one agent: climb to the outermost.
    private func outermostSameTool(_ pid: Int32) -> Int32 {
        let tool = classifications[pid]?.agentTool
        var current = pid
        while let parent = byPid[current]?.ppid, parent > 1, classifications[parent]?.agentTool == tool {
            current = parent
        }
        return current
    }

    /// The ancestor launchd started directly.
    private func launchRoot(of pid: Int32) -> Int32 {
        var current = pid
        var hops = 0
        while let parent = byPid[current]?.ppid, parent > 1, byPid[parent] != nil, hops < 64 {
            current = parent
            hops += 1
        }
        return current
    }
}
