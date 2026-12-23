@testable import Engine
@testable import ProcessList
import XCTest

final class ProcessListTests: XCTestCase {
    func testHeaviestProcessComesFirstWhoeverOwnsIt() {
        let list = ProcessList(snapshot([proc(1, cpu: 5, owner: "app"), proc(2, cpu: 90, owner: "agent"), proc(3, cpu: 40, owner: "app")]), ListState())
        XCTAssertEqual(pids(list), [2, 3, 1])
        XCTAssertEqual(list.totals?.count, 3)
        XCTAssertEqual(list.totals?.figures.cpuPct, 135)
    }

    func testEqualRowsKeepTheirPlaces() {
        let list = ProcessList(snapshot([proc(9, owner: "app"), proc(4, owner: "app"), proc(7, owner: "app")]), ListState())
        XCTAssertEqual(pids(list), [4, 7, 9])
    }

    func testScopeOwnerAndSearchNarrowTheList() {
        let all = snapshot([proc(1, cpu: 3, owner: "agent"), proc(2, cpu: 2, owner: "app"), proc(3, cpu: 1, owner: "gone")])
        var state = ListState()
        state.scope = .agents
        XCTAssertEqual(pids(ProcessList(all, state)), [1, 3], "an exited agent's work still counts as an agent's")
        state.ownerId = "app"
        XCTAssertEqual(pids(ProcessList(all, state)), [2], "an owner beats the scope")
        state.ownerId = nil
        state.scope = .all
        state.filter = "fix LOGIN"
        XCTAssertEqual(pids(ProcessList(all, state)), [1], "search finds the chat's title")
        state.filter = "nothing"
        guard case .empty = ProcessList(all, state).rows[0] else { return XCTFail("expected the empty row") }
    }

    func testSortingByChatPutsRowsWithoutOneLast() {
        var state = ListState()
        let all = snapshot([proc(1, owner: "app"), proc(2, owner: "agent")])
        for descending in [true, false] {
            state.sort = Sort(column: .chat, descending: descending)
            XCTAssertEqual(pids(ProcessList(all, state)), [2, 1])
        }
    }

    func testAnOpenProcessShowsWhatStartedIt() {
        var state = ListState()
        state.open = [.process(3)]
        let list = ProcessList(snapshot([proc(1, owner: "app"), proc(2, parent: 1, owner: "agent"), proc(3, parent: 2, cpu: 9, owner: "agent")]), state)
        guard case let .detail(_, chain) = list.rows[1] else { return XCTFail("expected the detail under its process") }
        XCTAssertEqual(chain.map(\.pid), [2, 3])
    }

    func testAParentLoopEnds() {
        let a = proc(5, parent: 6, owner: "app"), b = proc(6, parent: 5, owner: "app")
        XCTAssertEqual(ProcessList.ancestry(a, [5: a, 6: b]).map(\.pid), [6, 5])
    }

    func testOwnersShowEveryAgentButOnlyEightApps() {
        var state = ListState()
        state.view = .owners
        let apps = (0..<12).map { group("app\($0)", .app) }
        let procs = apps.enumerated().map { proc(Int32($0.offset + 10), owner: $0.element.id) }
        var list = ProcessList(snapshot(procs, groups: apps), state)
        XCTAssertEqual(list.rows.count, 1 + 8 + 1)
        guard case .more(.apps, hidden: 4) = list.rows.last else { return XCTFail("expected 4 hidden apps") }
        state.fullSections = [.apps]
        list = ProcessList(snapshot(procs, groups: apps), state)
        XCTAssertEqual(list.rows.count, 1 + 12)
    }

    func testCategoriesAddUpToEveryProcess() {
        var state = ListState()
        state.view = .breakdown
        state.metric = .memory
        state.sort = Sort(column: .memory, descending: true)
        var launcher = proc(20, parent: 2, owner: "agent"), server = proc(21, parent: 20, owner: "agent")
        launcher.command = "npm exec chrome-devtools-mcp@latest --autoConnect"
        server.command = "node server.js"
        var all = [proc(1, owner: "app"), proc(2, owner: "agent"), launcher, server, proc(3, owner: "gone")]
        for index in all.indices { all[index].memoryBytes = UInt64(index + 1) * 1000 }
        var chat = group("agent", .agent, agent: "Claude Code", chat: "Fix login")
        chat.agent = AgentInfo(tool: "claude", toolName: "Claude Code", pid: 2, startedAt: 0)
        let owners = [group("app", .app), chat, group("gone", .orphaned)]
        let rows = ProcessList(snapshot(all, groups: owners), state).rows
        var sizes: [Purpose: UInt64] = [:], total: UInt64?
        for row in rows {
            if case let .category(category, totals, _, _, _) = row { sizes[category] = totals.memoryBytes }
            if case let .ledger(_, _, bytes) = row, total == nil { total = bytes }
        }
        XCTAssertEqual(sizes.values.reduce(0, +), 15000)
        XCTAssertEqual(total, 15000)
        XCTAssertEqual(sizes[.leftovers], 5000)
        state.open = [.category(.helpers)]
        let parts = ProcessList(snapshot(all, groups: owners), state).rows.compactMap { row -> String? in
            if case let .part(_, part, _, _) = row { "\(part.name) \(part.count)" } else { nil }
        }
        XCTAssertEqual(parts, ["chrome-devtools-mcp 2"], "a launcher and the server it starts are one helper")
        state.open.insert(.part(.helpers, "chrome-devtools-mcp"))
        let shown = ProcessList(snapshot(all, groups: owners), state).rows.compactMap { row -> Int32? in if case let .member(proc, _, _) = row { proc.pid } else { nil } }
        XCTAssertEqual(shown, [20, 21], "each process can be picked, and quit, on its own")
    }

    func testQuietChatsAndUsedContainersAreNotMistakenForWaste() {
        var quiet = group("agent", .agent, agent: "Claude Code", chat: "Fix login")
        quiet.agent = AgentInfo(tool: "claude", toolName: "Claude Code", pid: 2, startedAt: 0, quietSince: 1000)
        XCTAssertNil(quiet.quietFor(now: 1000 + 29 * 60))
        XCTAssertEqual(Purpose.of(proc(2, owner: "agent"), owner: quiet, now: 1000 + 31 * 60), .quiet)
        quiet.agent?.quietSince = nil
        XCTAssertEqual(Purpose.of(proc(2, owner: "agent"), owner: quiet, now: 1e9), .agents, "a working chat is never quiet")
        var database = proc(-5, owner: "gone")
        database.containerId = "abc"
        database.containerInUse = true
        let gone = group("gone", .orphaned, agent: "Claude Code")
        XCTAssertEqual(Purpose.of(database, owner: gone, now: 0), .containers, "another chat may be using what a finished one started")
        database.containerInUse = false
        XCTAssertEqual(Purpose.of(database, owner: gone, now: 0), .leftovers)
    }

    func testOneWarningAfterAMinuteOfThrashing() {
        var watch = MemoryWatch()
        var warnings: [Double] = []
        for second in stride(from: 0.0, through: 45 * 60, by: 10) {
            var reading = snapshot([])
            reading.takenAt = second
            reading.system.memory.churnPerSec = second < 20 * 60 || second >= 32 * 60 ? 500 * 1024 * 1024 : 0
            if watch.add(reading) { warnings.append(second) }
        }
        XCTAssertEqual(warnings.first, 60, "a short burst is normal")
        XCTAssertEqual(warnings.count, 2, "a second one only after half an hour")
        XCTAssertGreaterThanOrEqual(warnings[1] - warnings[0], 30 * 60)
    }

    func testFormats() {
        XCTAssertEqual(Format.bytes(UInt64(1_610_612_736)), "1.50 GB")
        XCTAssertEqual(Format.bytes(UInt64(1_084_227_584)), "1.01 GB")
        XCTAssertEqual(Format.decimal(9.96, 1), "10.0")
        XCTAssertEqual(Format.integer(1_234_567), "1,234,567")
        XCTAssertEqual(Format.integer(999), "999")
        XCTAssertEqual(Format.rate(0.4), "0 B/s")
        XCTAssertEqual(Format.since(0, now: 59), "59s")
        XCTAssertEqual(Format.since(0, now: 3_660), "1h 1m")
        XCTAssertEqual(Format.since(0, now: 90_000), "1d 1h")
    }

    // MARK: Fixtures

    private func pids(_ list: ProcessList) -> [Int32] {
        list.rows.compactMap { if case let .process(proc, _, _) = $0 { proc.pid } else { nil } }
    }

    private func proc(_ pid: Int32, parent: Int32 = 1, cpu: Double = 0, owner: String) -> Proc {
        Proc(
            pid: pid, ppid: parent, name: "p\(pid)", icon: "x", groupId: owner, isCommand: false, user: "me", cpuPct: cpu, memoryBytes: 0,
            powerWatts: 0, diskReadPerSec: 0, diskWritePerSec: 0, threads: 1, idleWakeupsPerSec: 0, command: "p\(pid)", startedAt: 0, killable: true
        )
    }

    private func group(_ id: String, _ kind: GroupKind, agent: String? = nil, chat: String? = nil) -> Group {
        Group(
            id: id, kind: kind, title: chat ?? id, icon: "x", agentName: agent, chat: chat.map { ChatInfo(title: $0) }, cpuPct: 0, memoryBytes: 0,
            powerWatts: 0, diskReadPerSec: 0, diskWritePerSec: 0, idleWakeupsPerSec: 0, threads: 0, processCount: 1
        )
    }

    private func snapshot(_ processes: [Proc], groups: [Group]? = nil) -> Snapshot {
        let system = SystemFigures(
            cpu: CPUFigures(userPct: 0, systemPct: 0, idlePct: 100, threads: 0, processes: 0, history: []),
            memory: MemoryFigures(
                physicalBytes: 1 << 34, usedBytes: 0, appBytes: 0, wiredBytes: 0, compressedBytes: 0, cachedFilesBytes: 0, swapUsedBytes: 0,
                churnPerSec: 0, pressurePct: 0, pressureLevel: .normal, history: []
            ),
            disk: DiskFigures(readBytesPerSec: 0, writtenBytesPerSec: 0), logicalCores: 8, loadAverage: []
        )
        let owners = groups ?? [
            group("app", .app), group("agent", .agent, agent: "Claude Code", chat: "Fix login"), group("gone", .orphaned, agent: "Claude Code", chat: "Old work"),
        ]
        return Snapshot(takenAt: 0, intervalSec: 2, complete: true, system: system, groups: owners, processes: processes)
    }
}
