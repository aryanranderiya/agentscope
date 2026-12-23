import Foundation

/// What the UI renders: one tick of rates, attribution and footer figures.
public struct Snapshot: Codable, Sendable {
    public var takenAt: Double
    public var intervalSec: Double
    public var complete: Bool
    public var system: SystemFigures
    public var groups: [Group]
    public var processes: [Process]
}

public struct SystemFigures: Codable, Sendable {
    public var cpu: CPUFigures
    public var memory: MemoryFigures
    public var disk: DiskFigures
    public var logicalCores: Int
    public var loadAverage: [Double]
}

public struct CPUFigures: Codable, Sendable {
    public var userPct: Double
    public var systemPct: Double
    public var idlePct: Double
    public var threads: Int
    public var processes: Int
    public var history: [CPUPoint]
}

public struct CPUPoint: Codable, Sendable {
    public var user: Double
    public var system: Double
}

public struct MemoryFigures: Codable, Sendable {
    public var physicalBytes: UInt64
    public var usedBytes: UInt64
    public var appBytes: UInt64
    public var wiredBytes: UInt64
    public var compressedBytes: UInt64
    public var cachedFilesBytes: UInt64
    public var swapUsedBytes: UInt64
    /// Bytes a second both compressed and uncompressed: memory in use that no longer fits.
    public var churnPerSec: Double
    public var pressurePct: Double
    public var pressureLevel: PressureLevel
    public var history: [PressurePoint]
}

public enum PressureLevel: String, Codable, Sendable {
    case normal, warning, critical
}

public struct PressurePoint: Codable, Sendable {
    public var pct: Double
    public var level: PressureLevel
}

public struct DiskFigures: Codable, Sendable {
    public var readBytesPerSec: Double
    public var writtenBytesPerSec: Double
}

public enum GroupKind: String, Codable, Sendable {
    case agent, orphaned, app, simulator, terminal, system, other
}

/// A set of processes that one owner is responsible for: an agent, an app, your terminals, or the system.
public struct Group: Codable, Sendable {
    public var id: String
    public var kind: GroupKind
    public var title: String
    public var subtitle: String?
    public var icon: String
    /// The agent's product name ("Claude Code"), for running and exited agents alike.
    public var agentName: String?
    public var chat: ChatInfo?
    public var agent: AgentInfo?
    public var folder: String?
    public var cpuPct: Double
    public var memoryBytes: UInt64
    public var powerWatts: Double
    public var diskReadPerSec: Double
    public var diskWritePerSec: Double
    public var idleWakeupsPerSec: Double
    public var threads: Int
    public var processCount: Int
    /// Nil while the owner has stayed idle or small.
    public var cpuHistory: [Double]?
    public var memoryHistory: [UInt64]?
    public var activity: String?
}

/// The Conductor chat an agent belongs to.
public struct ChatInfo: Codable, Sendable {
    public var title: String
    public var workspace: String?
    public var link: String?
}

public struct AgentInfo: Codable, Sendable {
    public var tool: String
    public var toolName: String
    public var pid: Int32
    public var sessionTitle: String?
    public var status: String?
    public var model: String?
    public var costUsd: Double?
    public var contextPct: Double?
    public var workspace: String?
    public var branch: String?
    public var startedAt: Double
    /// When the chat last did anything; nil while it is working or when that is not known.
    public var quietSince: Double?
}

public struct Process: Codable, Sendable {
    public var pid: Int32
    public var ppid: Int32
    public var name: String
    public var role: String?
    public var icon: String
    public var groupId: String
    /// Run by an agent through its shell tool, rather than a helper it keeps running.
    public var isCommand: Bool
    public var user: String
    public var cpuPct: Double
    public var memoryBytes: UInt64
    public var powerWatts: Double
    public var diskReadPerSec: Double
    public var diskWritePerSec: Double
    public var threads: Int32
    public var idleWakeupsPerSec: Double
    public var cwd: String?
    public var command: String
    public var startedAt: Double
    public var killable: Bool
    /// Set for a container inside OrbStack; its pid is a made-up negative number.
    public var containerId: String?
    /// A container that has sent network traffic lately, so something still uses it.
    public var containerInUse: Bool?
    /// Nil while the process has stayed idle or small.
    public var cpuHistory: [Double]?
    public var memoryHistory: [UInt64]?
}
