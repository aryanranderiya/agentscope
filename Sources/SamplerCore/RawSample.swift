import Foundation

/// One read of every process and of the system's counters, before any rates are computed.
public struct RawSample: Codable, Sendable {
    public var takenAtNs: UInt64
    public var system: RawSystem
    public var processes: [RawProcess]
}

public struct RawProcess: Codable, Sendable {
    public var pid: Int32
    public var ppid: Int32
    public var uid: UInt32
    public var name: String
    public var path: String?
    public var args: [String]
    /// Only the attribution keys in `AttributionEnv.keys`; never the full environment.
    public var env: [String: String]
    public var cwd: String?
    public var startedAtSec: Double
    public var cpuTimeNs: UInt64
    public var footprintBytes: UInt64
    public var residentBytes: UInt64
    public var threads: Int32
    public var diskReadBytes: UInt64
    public var diskWrittenBytes: UInt64
    public var energyNj: UInt64
    public var idleWakeups: UInt64
}

public struct RawSystem: Codable, Sendable {
    public var cpuTicksUser: UInt64
    public var cpuTicksSystem: UInt64
    public var cpuTicksIdle: UInt64
    public var cpuTicksNice: UInt64
    public var logicalCores: Int
    public var pageSize: UInt64
    public var physicalMemoryBytes: UInt64
    /// vm.pages: pages the VM manages; the rest of physical memory is held by firmware and the kernel.
    public var managedPages: UInt64
    public var internalPages: UInt64
    public var purgeablePages: UInt64
    public var externalPages: UInt64
    public var wiredPages: UInt64
    /// vm.page_wired_count: the kernel's own wired total, which Activity Monitor's "Memory Used" counts.
    public var kernelWiredPages: UInt64
    public var compressorPages: UInt64
    public var freePages: UInt64
    public var speculativePages: UInt64
    public var swapUsedBytes: UInt64
    public var swapTotalBytes: UInt64
    /// kern.memorystatus_level: percent of memory the kernel considers available.
    public var memoryStatusLevel: Int32
    /// kern.memorystatus_vm_pressure_level: 1 normal, 2 warning, 4 critical.
    public var pressureLevel: Int32
    public var loadAverage: [Double]
}

/// Environment keys that tie a process to an agent, terminal pane or workspace.
public enum AttributionEnv {
    public static let keys: Set<String> = [
        "CONDUCTOR_WORKSPACE_NAME", "CONDUCTOR_WORKSPACE_PATH", "CONDUCTOR_WORKSPACE_ID",
        "CONDUCTOR_SESSION_ID", "CONDUCTOR_ROOT_PATH",
        "CLAUDE_CODE_SESSION_ID", "CLAUDE_PID", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT",
        "CODEX_THREAD_ID", "CODEX_SESSION_ID", "OPENCODE", "OPENCODE_SESSION_ID",
        "REX_BLOCK", "REX_SERVER", "TERM_PROGRAM", "__CFBundleIdentifier",
    ]
}

public enum SamplerSocket {
    public static let path = "/var/run/agentscope.sock"
}
