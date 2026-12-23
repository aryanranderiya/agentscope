import Darwin
import Foundation
import SamplerCore

/// Turns successive raw samples into snapshots: rates, footer figures, attribution and history.
public final class Monitor {
    private let source: SampleSource
    private let conductor = ConductorStore()
    private let git = GitInfo()
    private let containerStore = ContainerStore()
    private let worktrees = SubagentWorktrees()
    private var previous: RawSample?
    private var cpuHistory = Ring<CPUPoint>(capacity: Monitor.historyLength)
    private var pressureHistory = Ring<PressurePoint>(capacity: Monitor.historyLength)
    private var groupCPU: [String: Ring<Double>] = [:]
    private var groupMemory: [String: Ring<UInt64>] = [:]
    private var trafficBefore: (compressed: UInt64, uncompressed: UInt64, atNs: UInt64)?
    /// Points each reading adds to the histories: more than one when readings come slower than the time axis.
    private var points = 1
    private var known: [Int32: KnownProcess] = [:]
    private var processCPU: [ProcessKey: Ring<Double>] = [:]
    private var processMemory: [ProcessKey: Ring<UInt64>] = [:]
    private var userNames: [UInt32: String] = [:]
    private let myUid = getuid()
    private let myPid = getpid()

    public static let historyLength = 240
    /// Seconds one point of history stands for.
    public static let secondsPerPoint = 2.0
    /// Below these a process's or owner's history draws as blank, so it is not sent: most of the ~1,000 processes are idle.
    private static let notableCPU = 2.0
    private static let notableMemory: UInt64 = 64 << 20

    public init(source: SampleSource) {
        self.source = source
    }

    public func tick() throws -> Snapshot {
        let sample = try source.take()
        defer { previous = sample }
        let interval = previous.map { Double(sample.takenAtNs &- $0.takenAtNs) / 1e9 } ?? 0
        points = min(Self.historyLength, max(1, Int((interval / Self.secondsPerPoint).rounded())))
        let before = Dictionary(previous?.processes.map { ($0.pid, $0) } ?? [], uniquingKeysWith: { first, _ in first })
        let classifications = classify(sample.processes)
        var attribution = Attribution(sample: sample, classifications: classifications, conductor: conductor, git: git, myUid: myUid)
        let containers = containerStore.containers
        let host = containers.isEmpty ? nil : sample.processes.first { $0.name == "OrbStack Helper" && $0.args.contains("vmgr") }
        for container in containers {
            attribution.assign(container, host: host?.pid, worktrees: worktrees, conductor: conductor, git: git)
        }

        var processes: [Process] = []
        processes.reserveCapacity(sample.processes.count + containers.count)
        for raw in sample.processes {
            let old = before[raw.pid].flatMap { $0.startedAtSec == raw.startedAtSec ? $0 : nil }
            // A process missing from the previous sample started since, so everything it has used is from this interval.
            let rate = { (now: UInt64, then: UInt64?) -> Double in
                let then = then ?? 0
                guard interval > 0, now >= then else { return 0 }
                return Double(now - then) / interval
            }
            let classification = classifications[raw.pid]!
            var cpuPct = rate(raw.cpuTimeNs, old?.cpuTimeNs) / 1e9 * 100
            var memory = raw.footprintBytes
            if raw.pid == host?.pid {
                // The virtual machine's figures include every container listed beside it; leave it only what is its own.
                cpuPct = max(0, cpuPct - containers.reduce(0) { $0 + $1.cpuPct })
                memory -= min(memory, containers.reduce(0) { $0 + $1.memoryBytes })
            }
            let history = record(ProcessKey(pid: raw.pid, startedAt: raw.startedAtSec), cpu: cpuPct, memory: memory)
            processes.append(Process(
                pid: raw.pid, ppid: raw.ppid, name: classification.label,
                role: classification.role, icon: classification.icon,
                groupId: attribution.groupId[raw.pid] ?? "system",
                isCommand: attribution.isCommand.contains(raw.pid),
                user: userName(raw.uid),
                cpuPct: cpuPct,
                memoryBytes: memory,
                powerWatts: rate(raw.energyNj, old?.energyNj) / 1e9,
                diskReadPerSec: rate(raw.diskReadBytes, old?.diskReadBytes),
                diskWritePerSec: rate(raw.diskWrittenBytes, old?.diskWrittenBytes),
                threads: raw.threads,
                idleWakeupsPerSec: rate(raw.idleWakeups, old?.idleWakeups),
                cwd: raw.cwd,
                command: raw.args.joined(separator: " "),
                startedAt: raw.startedAtSec,
                killable: raw.uid == myUid && raw.pid != myPid && raw.pid > 1,
                cpuHistory: history.cpu, memoryHistory: history.memory
            ))
        }
        for container in containers {
            let history = record(ProcessKey(pid: container.listId, startedAt: container.createdAt), cpu: container.cpuPct, memory: container.memoryBytes)
            processes.append(Process(
                pid: container.listId, ppid: host?.pid ?? 0, name: container.name, icon: Classifier.icon(image: container.image),
                groupId: attribution.groupId[container.listId]!, isCommand: attribution.isCommand.contains(container.listId),
                user: "container", cpuPct: container.cpuPct, memoryBytes: container.memoryBytes, powerWatts: 0, diskReadPerSec: 0,
                diskWritePerSec: 0, threads: container.threads, idleWakeupsPerSec: 0, cwd: container.folder,
                command: container.image, startedAt: container.createdAt, killable: false, containerId: container.id, containerInUse: container.isInUse,
                cpuHistory: history.cpu, memoryHistory: history.memory
            ))
        }
        let live = Set(processes.map { ProcessKey(pid: $0.pid, startedAt: $0.startedAt) })
        processCPU = processCPU.filter { live.contains($0.key) }
        processMemory = processMemory.filter { live.contains($0.key) }

        let groups = summarize(attribution.groups, processes: processes)
        let system = systemFigures(sample, interval: interval, processes: processes)
        return Snapshot(
            takenAt: Date().timeIntervalSince1970, intervalSec: interval, complete: previous != nil,
            system: system, groups: groups, processes: processes
        )
    }

    /// Adds a reading to a row's history and returns what is worth drawing of it.
    private func record(_ key: ProcessKey, cpu: Double, memory: UInt64) -> (cpu: [Double]?, memory: [UInt64]?) {
        processCPU[key, default: Ring(capacity: Self.historyLength)].append(cpu.rounded(), times: points)
        processMemory[key, default: Ring(capacity: Self.historyLength)].append(memory, times: points)
        let cpuValues = processCPU[key]!.values
        return (cpuValues.contains { $0 >= Self.notableCPU } ? cpuValues : nil, memory >= Self.notableMemory ? processMemory[key]!.values : nil)
    }

    /// Naming a process is the costliest step of a tick, so it is redone only when a process is new or has exec'd into something else.
    private func classify(_ processes: [RawProcess]) -> [Int32: Classification] {
        var next: [Int32: KnownProcess] = [:]
        next.reserveCapacity(processes.count)
        for raw in processes {
            if let seen = known[raw.pid], seen.path == raw.path, seen.args == raw.args {
                next[raw.pid] = seen
            } else {
                next[raw.pid] = KnownProcess(path: raw.path, args: raw.args, classification: Classifier.classify(raw))
            }
        }
        known = next
        return next.mapValues(\.classification)
    }

    private func summarize(_ seeds: [GroupSeed], processes: [Process]) -> [Group] {
        let members = Dictionary(grouping: processes, by: \.groupId)
        var live = Set<String>()
        let groups = seeds.compactMap { seed -> Group? in
            let own = members[seed.id] ?? []
            guard !own.isEmpty else { return nil }
            live.insert(seed.id)
            let cpu = own.reduce(0) { $0 + $1.cpuPct }
            let memory = own.reduce(UInt64(0)) { $0 + $1.memoryBytes }
            groupCPU[seed.id, default: Ring(capacity: Self.historyLength)].append(cpu.rounded(), times: points)
            groupMemory[seed.id, default: Ring(capacity: Self.historyLength)].append(memory, times: points)
            return Group(
                id: seed.id, kind: seed.kind, title: seed.title, subtitle: seed.subtitle, icon: seed.icon,
                agentName: seed.agentName, chat: seed.chat, agent: seed.agent, folder: seed.folder, cpuPct: cpu, memoryBytes: memory,
                powerWatts: own.reduce(0) { $0 + $1.powerWatts },
                diskReadPerSec: own.reduce(0) { $0 + $1.diskReadPerSec },
                diskWritePerSec: own.reduce(0) { $0 + $1.diskWritePerSec },
                idleWakeupsPerSec: own.reduce(0) { $0 + $1.idleWakeupsPerSec },
                threads: own.reduce(0) { $0 + Int($1.threads) }, processCount: own.count,
                cpuHistory: groupCPU[seed.id]!.values.contains { $0 >= Self.notableCPU } ? groupCPU[seed.id]!.values : nil,
                memoryHistory: memory >= Self.notableMemory ? groupMemory[seed.id]!.values : nil,
                activity: activity(of: own)
            )
        }
        groupCPU = groupCPU.filter { live.contains($0.key) }
        groupMemory = groupMemory.filter { live.contains($0.key) }
        return groups
    }

    /// The busiest commands an agent is running, e.g. "pytest · 4 workers, vite".
    private func activity(of processes: [Process]) -> String? {
        var seen = Set<String>()
        let roles = processes
            .filter(\.isCommand)
            .sorted { $0.cpuPct > $1.cpuPct }
            .map { $0.role ?? $0.name }
            .filter { seen.insert($0).inserted }
        return roles.isEmpty ? nil : roles.prefix(2).joined(separator: ", ")
    }

    private func systemFigures(_ sample: RawSample, interval: Double, processes: [Process]) -> SystemFigures {
        let now = sample.system
        let cpu: CPUPoint
        var idle = 0.0
        if let then = previous?.system {
            let user = Double(now.cpuTicksUser &- then.cpuTicksUser) + Double(now.cpuTicksNice &- then.cpuTicksNice)
            let system = Double(now.cpuTicksSystem &- then.cpuTicksSystem)
            let idleTicks = Double(now.cpuTicksIdle &- then.cpuTicksIdle)
            let total = max(user + system + idleTicks, 1)
            cpu = CPUPoint(user: user / total * 100, system: system / total * 100)
            idle = idleTicks / total * 100
            cpuHistory.append(cpu, times: points)
        } else {
            cpu = CPUPoint(user: 0, system: 0)
        }
        let page = now.pageSize
        let app = (now.internalPages - min(now.purgeablePages, now.internalPages)) * page
        let wired = now.wiredPages * page
        let compressed = now.compressorPages * page
        let kernelHeld = now.physicalMemoryBytes - min(now.managedPages * page, now.physicalMemoryBytes)
        let level: PressureLevel = switch now.pressureLevel {
        case 4: .critical
        case 2: .warning
        default: .normal
        }
        let pressure = PressurePoint(pct: Double(100 - now.memoryStatusLevel), level: level)
        pressureHistory.append(pressure, times: points)
        return SystemFigures(
            cpu: CPUFigures(
                userPct: cpu.user, systemPct: cpu.system, idlePct: idle,
                threads: processes.reduce(0) { $0 + Int($1.threads) }, processes: processes.count,
                history: cpuHistory.values
            ),
            memory: MemoryFigures(
                physicalBytes: now.physicalMemoryBytes, usedBytes: app + wired + compressed + kernelHeld, appBytes: app,
                wiredBytes: wired, compressedBytes: compressed,
                cachedFilesBytes: (now.externalPages + now.purgeablePages) * page,
                swapUsedBytes: now.swapUsedBytes, churnPerSec: memoryChurn(), pressurePct: pressure.pct, pressureLevel: level,
                history: pressureHistory.values
            ),
            disk: DiskFigures(
                readBytesPerSec: processes.reduce(0) { $0 + $1.diskReadPerSec },
                writtenBytesPerSec: processes.reduce(0) { $0 + $1.diskWritePerSec }
            ),
            logicalCores: now.logicalCores,
            loadAverage: now.loadAverage
        )
    }

    private func memoryChurn() -> Double {
        let now = SystemSampler.compressorTraffic(), atNs = clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)
        defer { trafficBefore = (now.compressed, now.uncompressed, atNs) }
        guard let before = trafficBefore, atNs > before.atNs else { return 0 }
        let pages = min(now.compressed &- before.compressed, now.uncompressed &- before.uncompressed)
        return Double(pages * now.pageSize) / (Double(atNs - before.atNs) / 1e9)
    }

    private func userName(_ uid: UInt32) -> String {
        if let name = userNames[uid] { return name }
        let name = getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? String(uid)
        userNames[uid] = name
        return name
    }
}

private struct KnownProcess {
    let path: String?
    let args: [String]
    let classification: Classification
}

/// A pid is reused; with its start time it names one process.
private struct ProcessKey: Hashable {
    let pid: Int32
    let startedAt: Double
}

struct Ring<Element> {
    let capacity: Int
    private(set) var values: [Element] = []

    init(capacity: Int) {
        self.capacity = capacity
    }

    mutating func append(_ value: Element, times: Int = 1) {
        values.append(contentsOf: repeatElement(value, count: times))
        if values.count > capacity { values.removeFirst(values.count - capacity) }
    }
}
