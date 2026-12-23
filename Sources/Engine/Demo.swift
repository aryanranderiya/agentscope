import Foundation

/// A made-up Mac for screenshots, so nobody's real chats or folders end up in them.
public enum Demo {
    private static let home = NSHomeDirectory()
    private static let mb: UInt64 = 1 << 20
    private static let now = Date().timeIntervalSince1970

    private struct Chat {
        let title: String, workspace: String, branch: String, tool: String, name: String, icon: String
        var quietMinutes: Double?
        let work: [(name: String, role: String?, icon: String, folder: String, cpu: Double, mb: UInt64, minutes: Double)]
    }

    private static let chats = [
        Chat(title: "Rebuild the checkout page", workspace: "lisbon", branch: "feat/checkout-rebuild", tool: "claude", name: "Claude Code", icon: "claude-code", work: [
            ("node", "next", "node", "apps/web", 142, 2310, 38), ("node", "tsc", "node", "apps/web", 96, 1240, 2), ("node", "vitest", "vite", "apps/web", 61, 640, 1),
        ]),
        Chat(title: "Speed up the test suite", workspace: "oslo", branch: "perf/faster-tests", tool: "claude", name: "Claude Code", icon: "claude-code", work: [
            ("python3.13", "pytest · 4 workers", "python", "services/api", 188, 980, 4), ("python3.13", "pytest worker", "python", "services/api", 74, 520, 4), ("uv", nil, "uv", "services/api", 0.4, 38, 4),
        ]),
        Chat(title: "Fix flaky login on Safari", workspace: "quito", branch: "fix/safari-login", tool: "codex", name: "Codex", icon: "codex", work: [
            ("node", "playwright", "node", "apps/web", 47, 710, 6), ("git", nil, "git", "apps/web", 12, 64, 0.1),
        ]),
        Chat(title: "Draft the October changelog", workspace: "hanoi", branch: "docs/changelog", tool: "claude", name: "Claude Code", icon: "claude-code", quietMinutes: 134, work: []),
        Chat(title: "Try the new search index", workspace: "cusco", branch: "spike/search-index", tool: "opencode", name: "OpenCode", icon: "opencode", quietMinutes: 47, work: [
            ("node", "vite", "vite", "apps/search", 0.6, 410, 190),
        ]),
    ]

    private static let apps: [(name: String, path: String, cpu: Double, mb: [UInt64])] = [
        ("Safari", "/System/Cryptexes/App/System/Applications/Safari.app", 14, [420, 690, 380, 350, 240]), ("Xcode", "/Applications/Xcode.app", 8, [1480, 320]),
        ("Music", "/System/Applications/Music.app", 3, [410]), ("Mail", "/System/Applications/Mail.app", 1, [380]), ("Notes", "/System/Applications/Notes.app", 0.2, [210]),
        ("Calendar", "/System/Applications/Calendar.app", 0.1, [160]), ("Messages", "/System/Applications/Messages.app", 0.3, [240]), ("Finder", "/System/Library/CoreServices/Finder.app", 2, [290]),
    ]

    public static func snapshot() -> Snapshot {
        var groups: [Group] = [], processes: [Process] = [], pid: Int32 = 2000

        func add(
            _ name: String, role: String? = nil, icon: String, group: String, parent: Int32 = 1, command: String? = nil, isCommand: Bool = false, folder: String? = nil, cpu: Double,
            memory: UInt64, minutes: Double, user: String = "me", container: String? = nil, inUse: Bool? = nil
        ) -> Int32 {
            pid += 37
            let id = container == nil ? pid : -pid
            processes.append(Process(
                pid: id, ppid: parent, name: name, role: role, icon: icon, groupId: group, isCommand: isCommand, user: user, cpuPct: cpu, memoryBytes: memory * mb, powerWatts: cpu / 45,
                diskReadPerSec: cpu * 9000, diskWritePerSec: cpu * 21000, threads: Int32(6 + memory / 40), idleWakeupsPerSec: cpu, cwd: folder, command: command ?? name, startedAt: now - minutes * 60,
                killable: container == nil && user == "me", containerId: container, containerInUse: inUse, cpuHistory: history(cpu, minutes, id), memoryHistory: history(Double(memory), minutes, id).map { UInt64($0) * mb }
            ))
            return id
        }

        func close(_ id: String, _ kind: GroupKind, _ title: String, icon: String, name: String? = nil, chat: ChatInfo? = nil, agent: AgentInfo? = nil, folder: String? = nil) {
            let own = processes.filter { $0.groupId == id }
            let cpu = own.reduce(0) { $0 + $1.cpuPct }, memory = own.reduce(UInt64(0)) { $0 + $1.memoryBytes }
            groups.append(Group(
                id: id, kind: kind, title: title, icon: icon, agentName: name, chat: chat, agent: agent, folder: folder, cpuPct: cpu, memoryBytes: memory, powerWatts: cpu / 45,
                diskReadPerSec: cpu * 9000, diskWritePerSec: cpu * 21000, idleWakeupsPerSec: cpu, threads: own.reduce(0) { $0 + Int($1.threads) }, processCount: own.count,
                cpuHistory: history(cpu, 60, Int32(own.count)), memoryHistory: history(Double(memory / mb), 60, Int32(own.count)).map { UInt64($0) * mb }
            ))
        }

        for (index, chat) in chats.enumerated() {
            let id = "agent:\(index)", folder = "\(home)/conductor/workspaces/shop/\(chat.workspace)", age = 90 + Double(index) * 55
            let agent = add(chat.tool, icon: "r:\(chat.icon)", group: id, folder: folder, cpu: chat.quietMinutes == nil ? 6.5 + Double(index) : 0.2, memory: 190 + UInt64(index) * 14, minutes: age)
            let shell = add("zsh", icon: "r:shell", group: id, parent: agent, folder: folder, cpu: 0, memory: 3, minutes: 8)
            for item in chat.work {
                _ = add(item.name, role: item.role, icon: "r:\(item.icon)", group: id, parent: shell, command: "\(item.name) \(item.role ?? "")", isCommand: true, folder: "\(folder)/\(item.folder)", cpu: item.cpu, memory: item.mb, minutes: item.minutes)
            }
            for server in ["github-mcp-server", "postgres-mcp", "docs-mcp"] {
                _ = add("node", role: "MCP · \(server)", icon: "r:node", group: id, parent: agent, command: "npx \(server)", folder: folder, cpu: 0.1, memory: 84 + UInt64(index) * 5, minutes: age)
            }
            let info = AgentInfo(
                tool: chat.tool, toolName: chat.name, pid: agent, sessionTitle: chat.title, status: chat.quietMinutes == nil ? "working" : "idle", workspace: chat.workspace, branch: chat.branch,
                startedAt: now - age * 60, quietSince: chat.quietMinutes.map { now - $0 * 60 }
            )
            close(id, .agent, chat.title, icon: "r:\(chat.icon)", name: chat.name, chat: ChatInfo(title: chat.title, workspace: chat.workspace), agent: info, folder: folder)
        }

        let old = "\(home)/conductor/workspaces/shop/tunis"
        _ = add("node", role: "storybook", icon: "r:node", group: "orphan", command: "node storybook dev", isCommand: true, folder: "\(old)/apps/web", cpu: 3.1, memory: 870, minutes: 2900)
        _ = add("redis", icon: "r:redis", group: "orphan", parent: 1, command: "redis:8-alpine", isCommand: true, folder: old, cpu: 0.4, memory: 18, minutes: 2900, user: "container", container: "demo-redis", inUse: false)
        close("orphan", .orphaned, "Compare icon libraries", icon: "r:claude-code", name: "Claude Code", chat: ChatInfo(title: "Compare icon libraries", workspace: "tunis"), folder: old)

        for app in apps {
            for (index, memory) in app.mb.enumerated() {
                _ = add(index == 0 ? app.name : app.name == "Safari" ? "Safari Web Content" : "\(app.name) Helper", icon: "a:\(app.path)", group: app.name, cpu: app.cpu / Double(index + 1), memory: memory, minutes: 1900)
            }
            close(app.name, .app, app.name, icon: "a:\(app.path)")
        }
        for (name, cpu, memory) in [("kernel_task", 64.0, 52), ("WindowServer", 38, 880), ("mds_stores", 9, 140), ("launchd", 1, 30), ("coreaudiod", 2, 44), ("bluetoothd", 0.4, 28)] as [(String, Double, UInt64)] {
            _ = add(name, icon: "x", group: "system", cpu: cpu, memory: memory, minutes: 2900, user: "root")
        }
        close("system", .system, "System", icon: "a:/System/Applications/System Settings.app")

        let asked = processes.reduce(UInt64(0)) { $0 + $1.memoryBytes }, gb = 1024 * mb
        let load = (0..<240).map { CPUPoint(user: 34 + 16 * wave($0, 7), system: 13 + 6 * wave($0, 3)) }
        let system = SystemFigures(
            cpu: CPUFigures(userPct: 46.2, systemPct: 15.4, idlePct: 38.4, threads: processes.reduce(0) { $0 + Int($1.threads) }, processes: processes.count, history: load),
            memory: MemoryFigures(
                physicalBytes: 16 * gb, usedBytes: 14 * gb, appBytes: min(asked, 7 * gb), wiredBytes: 3 * gb, compressedBytes: 4 * gb, cachedFilesBytes: 2 * gb, swapUsedBytes: 3 * gb,
                churnPerSec: 0, pressurePct: 58, pressureLevel: .warning, history: (0..<240).map { PressurePoint(pct: 48 + 12 * wave($0, 5), level: .warning) }
            ),
            disk: DiskFigures(readBytesPerSec: 6e6, writtenBytesPerSec: 14e6), logicalCores: 10, loadAverage: [6, 5, 4]
        )
        return Snapshot(takenAt: now, intervalSec: 2, complete: true, system: system, groups: groups, processes: processes)
    }

    /// The last five minutes of a figure: it wavers, and starts when its process did.
    private static func history(_ level: Double, _ minutes: Double, _ seed: Int32) -> [Double] {
        let points = min(150, max(1, Int(minutes * 30)))
        return (0..<points).map { (level * (0.72 + 0.34 * wave($0 + Int(abs(seed) % 97), 6))).rounded() }
    }

    /// Smooth, repeatable and between 0 and 1.
    private static func wave(_ step: Int, _ speed: Double) -> Double { 0.5 + 0.35 * sin(Double(step) / speed) + 0.15 * sin(Double(step) * 1.7) }
}
