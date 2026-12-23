@testable import AgentScopeApp
import AppKit
@testable import Engine
@testable import ProcessList
import XCTest

/// Real mouse and key events on a real table, in a window that is never shown.
final class TableViewTests: XCTestCase {
    private let recorder = Recorder()
    private var window: NSWindow!
    private var table: TableView!

    override func setUp() {
        table = TableView(painter: Painter(icons: Icons()))
        table.delegate = recorder
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 400), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = table
        show((1...100).map { proc(Int32($0)) })
    }

    func testClickingARowOpensIt() {
        click(x: 60, row: 2)
        XCTAssertEqual(recorder.events, ["select process(3)", "toggle process(3)"])
    }

    func testClickingTheAgentOrChatShowsItsOwner() {
        for column in [Column.agent, .chat] {
            recorder.events = []
            click(x: table.layout.spans[column]!.lowerBound + 20, row: 0)
            XCTAssertEqual(recorder.events, ["select process(1)", "owner agent"])
        }
    }

    func testARowThatMovesDuringTheClickIsStillTheOnePressed() {
        send(.leftMouseDown, x: 60, y: y(ofRow: 0))
        show([proc(50)] + (1...20).map { proc(Int32($0)) })
        send(.leftMouseUp, x: 60, y: y(ofRow: 0))
        XCTAssertEqual(recorder.events, ["select process(1)", "toggle process(1)"], "never process 50, which slid under the pointer")
    }

    func testDraggingOffARowDoesNothingMore() {
        send(.leftMouseDown, x: 60, y: y(ofRow: 1))
        send(.leftMouseUp, x: 60, y: y(ofRow: 4))
        XCTAssertEqual(recorder.events, ["select process(2)"])
    }

    func testClickingAHeadingSorts() {
        send(.leftMouseDown, x: table.layout.figures[1].span.lowerBound + 10, y: 10)
        send(.leftMouseDown, x: table.layout.spans[.chat]!.lowerBound + 10, y: 10)
        XCTAssertEqual(recorder.events, ["sort memory", "sort chat"])
    }

    func testScrollingStopsAtBothEnds() {
        table.scrollPages(-5)
        XCTAssertEqual(table.offset, 0)
        table.scrollPages(1000)
        XCTAssertEqual(table.visibleRows.upperBound, 100)
        let end = table.offset
        table.scrollPages(1)
        XCTAssertEqual(table.offset, end)
        show([proc(1)])
        XCTAssertEqual(table.offset, 0, "a list that got shorter does not leave the view past its end")
    }

    func testOnlyVisibleRowsAreConsidered() {
        XCTAssertLessThan(table.visibleRows.count, 15)
        table.scrollPages(4)
        XCTAssertGreaterThan(table.visibleRows.lowerBound, 20)
        XCTAssertLessThan(table.visibleRows.count, 15)
    }

    func testArrowKeysMoveAndOpen() {
        recorder.table = table
        key(NSDownArrowFunctionKey, 125)
        key(NSDownArrowFunctionKey, 125)
        key(NSRightArrowFunctionKey, 124)
        XCTAssertEqual(recorder.events, ["select process(1)", "select process(2)", "toggle process(2)"])
        for _ in 0..<40 { key(NSDownArrowFunctionKey, 125) }
        XCTAssertTrue(table.visibleRows.contains(41), "the list follows the selection")
    }

    func testAnEmptyListTakesClicksSafely() {
        table.show(.init())
        send(.leftMouseDown, x: 60, y: 60)
        send(.leftMouseUp, x: 60, y: 60)
        XCTAssertEqual(recorder.events, [])
    }

    func testVoiceOverReadsRows() {
        let rows = table.accessibilityChildren() as? [NSAccessibilityElement]
        XCTAssertEqual(rows?.first?.accessibilityLabel(), "p1, started by Claude Code, Fix login, 0.0 percent CPU, 0 bytes")
        XCTAssertEqual(rows?.first?.accessibilityPerformPress(), true)
        XCTAssertEqual(recorder.events, ["toggle process(1)"])
    }

    func testMenusOfferOnlyWhatIsSafe() {
        let titles = { (proc: Proc) in Actions.menu(for: proc, owner: nil) { _ in }.items.map(\.title) }
        XCTAssertTrue(titles(proc(5)).contains("Force Quit"))
        var system = proc(6)
        system.killable = false
        XCTAssertFalse(titles(system).contains { $0.contains("Quit") })
        var container = system
        container.containerId = "abc"
        XCTAssertTrue(titles(container).contains("Stop Container"))
        XCTAssertFalse(titles(container).contains { $0.contains("PID") }, "a container's pid is made up")
    }

    func testALineForSeveralProcessesCanQuitThemAll() {
        var system = proc(6)
        system.killable = false
        let titles = { (procs: [Proc]) in Actions.menu(forAll: procs, owners: []) { _ in }?.items.map(\.title) }
        XCTAssertEqual(titles([proc(1), proc(2), system]), ["Quit 2 Processes", "Force Quit 2 Processes"])
        XCTAssertNil(titles([system]))
    }

    // MARK: Helpers

    private func show(_ procs: [Proc]) {
        let owner = Group(
            id: "agent", kind: .agent, title: "Fix login", icon: "x", agentName: "Claude Code", chat: ChatInfo(title: "Fix login"), cpuPct: 0, memoryBytes: 0,
            powerWatts: 0, diskReadPerSec: 0, diskWritePerSec: 0, idleWakeupsPerSec: 0, threads: 0, processCount: 1
        )
        table.show(.init(rows: procs.map { .process($0, owner: owner, open: false) }))
    }

    private func proc(_ pid: Int32) -> Proc {
        Proc(
            pid: pid, ppid: 1, name: "p\(pid)", icon: "x", groupId: "agent", isCommand: false, user: "me", cpuPct: 0, memoryBytes: 0, powerWatts: 0,
            diskReadPerSec: 0, diskWritePerSec: 0, threads: 1, idleWakeupsPerSec: 0, command: "p\(pid)", startedAt: 0, killable: true
        )
    }

    private func y(ofRow row: Int) -> CGFloat { table.frame(ofRow: row).midY }

    private func click(x: CGFloat, row: Int) {
        send(.leftMouseDown, x: x, y: y(ofRow: row))
        send(.leftMouseUp, x: x, y: y(ofRow: row))
    }

    private func send(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) {
        let event = NSEvent.mouseEvent(
            with: type, location: table.convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
            context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        )!
        if type == .leftMouseDown { table.mouseDown(with: event) } else { table.mouseUp(with: event) }
    }

    private func key(_ character: Int, _ code: UInt16) {
        let text = String(UnicodeScalar(UInt32(character))!)
        table.keyDown(with: NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .function, timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: text,
            charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
        )!)
    }
}

private final class Recorder: TableViewDelegate {
    var events: [String] = []
    /// When set, selecting works as in the app: the table is told what is selected.
    weak var table: TableView?

    func tableDidSelect(_ selection: Selection?) {
        events.append("select " + (selection.map { "\($0)" } ?? "none"))
        table?.selection = selection
    }

    func tableDidToggle(_ selection: Selection) { events.append("toggle \(selection)") }
    func tableDidOpenOwner(_ id: String) { events.append("owner \(id)") }
    func tableDidExpand(_ section: Section) { events.append("expand \(section)") }
    func tableDidSort(by column: Column) { events.append("sort \(column)") }
    func tableMenu(for selection: Selection) -> NSMenu? { nil }
    func tableDidReveal(_ folder: String) { events.append("reveal \(folder)") }
    func tableDidCopy() { events.append("copy") }
}
