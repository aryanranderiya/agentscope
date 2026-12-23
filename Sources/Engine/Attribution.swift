import Foundation
import SamplerCore

struct GroupSeed {
    var id: String
    var kind: GroupKind
    var title: String
    var subtitle: String?
    var icon: String
    var agentName: String?
    var chat: ChatInfo?
    var agent: AgentInfo?
    var folder: String?
}

/// Decides who is responsible for each process.
///
/// Order: the iPhone Simulator; the nearest agent ancestor; the installed app it belongs to; an agent named in the process's environment (detached work);
/// a session that has exited (orphaned work); the nearest app ancestor; the system; else the
/// launchd job that started it.
struct Attribution {
    private(set) var groupId: [Int32: String] = [:]
    /// Processes an agent ran through its shell tool: its actual work, as opposed to MCP or language servers.
    private(set) var isCommand: Set<Int32> = []
    var groups: [GroupSeed] { order.compactMap { seeds[$0] } }

    private let byPid: [Int32: RawProcess]
    private let classifications: [Int32: Classification]
    private var seeds: [String: GroupSeed] = [:]
    private var order: [String] = []
    /// Live agent process for each session id, so detached work joins its agent instead of looking orphaned.
    private var agentBySession: [String: Int32] = [:]
    private var agentsByWorkspace: [String: [Int32]] = [:]

    init(sample: RawSample, classifications: [Int32: Classification], conductor: ConductorStore, git: GitInfo, myUid: UInt32) {
        byPid = Dictionary(sample.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        self.classifications = classifications
        for process in sample.processes where classifications[process.pid]?.agentTool != nil {
            if let session = Self.sessionId(process) { agentBySession[session] = process.pid }
            if let workspace = process.cwd.flatMap(Self.conductorWorkspace), outermostSameTool(process.pid) == process.pid {
                agentsByWorkspace[workspace, default: []].append(process.pid)
            }
        }
        for process in sample.processes {
            groupId[process.pid] = assign(process, conductor: conductor, git: git, myUid: myUid)
        }
    }

    /// Who started a container, found from its project folder: the subagent that owns the worktree, else a live agent working in it, else OrbStack itself.
    mutating func assign(_ container: Container, host: Int32?, worktrees: SubagentWorktrees, conductor: ConductorStore, git: GitInfo) {
        let owner = container.folder.flatMap { folder -> String? in
            if let session = worktrees.sessionId(forPath: folder) {
                return agentBySession[session].map { "agent:\($0)" }
                    ?? orphanGroup(session: session, fallbackFolder: folder, workspaceName: nil, conductor: conductor)
            }
            let root = git.repo(containing: folder)?.root ?? folder
            return liveAgent(workingIn: root)
        }
        groupId[container.listId] = owner ?? host.flatMap { groupId[$0] } ?? "system"
        if owner != nil { isCommand.insert(container.listId) }
    }

    private func liveAgent(workingIn root: String) -> String? {
        let owners = byPid.values.compactMap { process -> String? in
            guard let cwd = process.cwd, cwd == root || cwd.hasPrefix(root + "/"), let id = groupId[process.pid], id.hasPrefix("agent:") else { return nil }
            return id
        }
        return Dictionary(grouping: owners) { $0 }.max { ($0.value.count, $0.key) < ($1.value.count, $1.key) }?.key
    }

    private mutating func assign(_ process: RawProcess, conductor: ConductorStore, git: GitInfo, myUid: UInt32) -> String {
        if let device = Self.simulatorDevice(process) {
            let id = "simulator"
            remember(GroupSeed(id: id, kind: .simulator, title: "iPhone Simulator", icon: "a:/Applications/Xcode.app", folder: device))
            return id
        }
        if let nearest = nearestAncestor(of: process.pid, where: { classifications[$0]?.agentTool != nil }) {
            let agentPid = outermostSameTool(nearest)
            if agentPid != process.pid, !Self.shells.contains(process.name), ranThroughShell(process.pid, below: agentPid) {
                isCommand.insert(process.pid)
            }
            return agentGroup(pid: agentPid, conductor: conductor, git: git)
        }
        // Dev servers agents start in a Rex tab are Rex's children, but the workspace they run in belongs to one chat.
        if let agentPid = workspaceAgent(process) {
            if !Self.shells.contains(process.name) { isCommand.insert(process.pid) }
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

    /// The one live agent of the Conductor workspace a terminal's process is running in.
    private func workspaceAgent(_ process: RawProcess) -> Int32? {
        guard let cwd = process.cwd, let workspace = Self.conductorWorkspace(cwd), let agents = agentsByWorkspace[workspace], agents.count == 1,
              nearestAncestor(of: process.pid, where: { byPid[$0]?.path.map(Self.isTerminal) == true }) != nil else { return nil }
        return agents[0]
    }

    /// ".../conductor/workspaces/<repo>/<name>" for a folder anywhere inside it.
    private static func conductorWorkspace(_ path: String) -> String? {
        let root = NSHomeDirectory() + "/conductor/workspaces/"
        guard path.hasPrefix(root) else { return nil }
        let parts = path.dropFirst(root.count).split(separator: "/")
        return parts.count >= 2 ? root + parts[0] + "/" + parts[1] : nil
    }

    private static func isTerminal(_ path: String) -> Bool {
        ["/Rex Server.app/", "/Rex.app/", "/Terminal.app/", "/iTerm.app/", "/Ghostty.app/", "/Warp.app/"].contains { path.contains($0) }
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
            branch: session?.branch ?? repo?.branch, startedAt: process.startedAtSec,
            quietSince: session?.status == "working" ? nil : session?.updatedAt
        )
        remember(GroupSeed(
            id: id, kind: .agent, title: session?.title ?? "\(Classifier.toolNames[tool] ?? tool) in \(workspace ?? "?")",
            subtitle: [workspace, info.branch].compactMap { $0 }.joined(separator: " · "),
            icon: classifications[pid]?.icon ?? "x",
            agentName: info.toolName, chat: Self.chat(session), agent: info, folder: folder
        ))
        return id
    }

    /// Work an agent session started that outlived the agent process.
    private mutating func orphanGroup(_ process: RawProcess, conductor: ConductorStore, git: GitInfo) -> String? {
        guard let sessionId = Self.sessionId(process) else { return nil }
        return orphanGroup(
            session: sessionId, fallbackFolder: process.env["CONDUCTOR_WORKSPACE_PATH"] ?? process.cwd,
            workspaceName: process.env["CONDUCTOR_WORKSPACE_NAME"], conductor: conductor
        )
    }

    private mutating func orphanGroup(session sessionId: String, fallbackFolder: String?, workspaceName: String?, conductor: ConductorStore) -> String {
        let id = "orphan:\(sessionId)"
        if seeds[id] != nil { return id }
        let session = conductor.session(id: sessionId)
        let tool = session?.agentType.flatMap { Classifier.agentTools[$0] != nil ? $0 : nil } ?? "claude"
        remember(GroupSeed(
            id: id, kind: .orphaned,
            title: session?.title ?? session?.directoryName ?? workspaceName ?? fallbackFolder.map(Self.folderName) ?? "Exited agent",
            subtitle: "Agent exited, still running", icon: "r:\(Classifier.agentTools[tool]!)",
            agentName: Classifier.toolNames[tool], chat: Self.chat(session),
            folder: session?.workspacePath ?? fallbackFolder
        ))
        return id
    }

    private static func chat(_ session: ConductorSession?) -> ChatInfo? {
        guard let session, let title = session.title else { return nil }
        return ChatInfo(title: title, workspace: session.directoryName, link: session.link)
    }

    /// A booted simulator is a whole second system of 200 or more processes, started by launchd rather than by whoever booted it.
    private static func simulatorDevice(_ process: RawProcess) -> String? {
        let paths = [process.path, process.args.first, process.args.dropFirst().first]
        guard paths.contains(where: { $0?.contains("/CoreSimulator/") == true || $0?.contains(".simruntime/") == true }) else { return nil }
        return NSHomeDirectory() + "/Library/Developer/CoreSimulator/Devices"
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
