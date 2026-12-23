import Engine
import Foundation

public typealias Proc = Engine.Process

public enum Metric: String, CaseIterable {
    case cpu = "CPU", memory = "Memory", energy = "Energy", disk = "Disk"
}

/// The figures both owners and processes carry, so one column definition serves both.
public protocol Figures {
    var cpuPct: Double { get }
    var memoryBytes: UInt64 { get }
    var powerWatts: Double { get }
    var idleWakeupsPerSec: Double { get }
    var threadCount: Int { get }
    var diskWritePerSec: Double { get }
    var diskReadPerSec: Double { get }
}

extension Proc: Figures { public var threadCount: Int { Int(threads) } }
extension Group: Figures { public var threadCount: Int { threads } }

public struct Totals: Figures {
    public private(set) var cpuPct = 0.0
    public private(set) var memoryBytes: UInt64 = 0
    public private(set) var powerWatts = 0.0
    public private(set) var idleWakeupsPerSec = 0.0
    public private(set) var threadCount = 0
    public private(set) var diskWritePerSec = 0.0
    public private(set) var diskReadPerSec = 0.0

    public init(_ rows: some Sequence<any Figures>) {
        for row in rows {
            cpuPct += row.cpuPct
            memoryBytes += row.memoryBytes
            powerWatts += row.powerWatts
            idleWakeupsPerSec += row.idleWakeupsPerSec
            threadCount += row.threadCount
            diskWritePerSec += row.diskWritePerSec
            diskReadPerSec += row.diskReadPerSec
        }
    }
}

public enum Column: Hashable {
    case name, agent, chat, cpu, memory, power, wakeups, threads, written, read, age, pid

    public var label: String {
        switch self {
        case .name: "Process"
        case .agent: "Agent or App"
        case .chat: "Chat"
        case .cpu: "% CPU"
        case .memory: "Memory"
        case .power: "Power"
        case .wakeups: "Idle Wake Ups"
        case .threads: "Threads"
        case .written: "Written/s"
        case .read: "Read/s"
        case .age: "Running"
        case .pid: "PID"
        }
    }

    public var width: Double {
        switch self {
        case .cpu, .threads: 64
        case .memory, .written, .read: 84
        case .power: 68
        case .wakeups: 96
        case .age: 72
        case .pid: 60
        case .agent: 128
        case .name, .chat: 0
        }
    }

    var isText: Bool { self == .name || self == .agent || self == .chat }

    func value(_ row: any Figures) -> Double {
        switch self {
        case .cpu: row.cpuPct
        case .memory: Double(row.memoryBytes)
        case .power: row.powerWatts
        case .wakeups: row.idleWakeupsPerSec
        case .threads: Double(row.threadCount)
        case .written: row.diskWritePerSec
        case .read: row.diskReadPerSec
        case .name, .agent, .chat, .age, .pid: 0
        }
    }

    /// The figure as shown; empty for the columns that belong to a single process.
    public func text(_ row: any Figures) -> String {
        switch self {
        case .cpu: Format.decimal(row.cpuPct, 1)
        case .memory: Format.bytes(row.memoryBytes)
        case .power: Format.watts(row.powerWatts)
        case .wakeups: Format.integer(Int(row.idleWakeupsPerSec.rounded()))
        case .threads: Format.integer(row.threadCount)
        case .written: Format.rate(row.diskWritePerSec)
        case .read: Format.rate(row.diskReadPerSec)
        case .name, .agent, .chat, .age, .pid: ""
        }
    }
}

public struct Sort: Equatable {
    public var column: Column
    public var descending: Bool

    public init(column: Column, descending: Bool) {
        self.column = column
        self.descending = descending
    }

    public static func standard(for metric: Metric, in view: ListView) -> Sort {
        Sort(column: view.columns(for: metric)[0], descending: true)
    }

    /// Clicking a header sorts by it, heaviest first; clicking again reverses.
    public func toggled(_ clicked: Column) -> Sort {
        column == clicked ? Sort(column: clicked, descending: !descending) : Sort(column: clicked, descending: !clicked.isText)
    }
}

public enum ListView: String, CaseIterable {
    case processes = "Processes", owners = "By Owner", breakdown = "Where It Goes"

    /// Primary figure first, as Activity Monitor orders them. How long a process has run says more than its thread count.
    public func columns(for metric: Metric) -> [Column] {
        switch (metric, self) {
        case (.cpu, .processes): [.cpu, .memory, .age, .pid]
        case (.cpu, .owners), (.cpu, .breakdown): [.cpu, .memory, .threads, .pid]
        case (.memory, .processes): [.memory, .cpu, .age, .pid]
        case (.memory, .owners), (.memory, .breakdown): [.memory, .cpu, .threads, .pid]
        case (.energy, .processes): [.power, .cpu, .age, .pid]
        case (.energy, .owners), (.energy, .breakdown): [.power, .cpu, .wakeups, .pid]
        case (.disk, _): [.written, .read, .cpu, .pid]
        }
    }
}

/// One owner for "is this heavy?": the history strips, the numbers and the tones all read these thresholds.
public enum Level {
    case idle, ok, warn, high

    /// In Activity Monitor's units: 100 is one full core.
    public static let cpuWarn = 50.0
    /// As a share of physical memory.
    public static let memoryWarn = 0.05

    public static func cpu(_ percent: Double) -> Level {
        percent >= 200 ? .high : percent >= cpuWarn ? .warn : percent >= 2 ? .ok : .idle
    }

    public static func memory(_ share: Double) -> Level {
        share >= 0.15 ? .high : share >= memoryWarn ? .warn : share >= 0.002 ? .ok : .idle
    }
}
