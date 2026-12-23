import AppKit
import Engine
import SamplerCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let main = MainView()
    private var window: NSWindow!
    private var feed: Feed!
    private var status: StatusMenu?
    private static let secondsInView = 2.0, secondsInBackground = 10.0
    private let redraws = Redraws(arguments: CommandLine.arguments)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let redraws { return redraws.run() }
        let picture = Picture(arguments: CommandLine.arguments)
        NSApp.mainMenu = Self.menu()
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820), styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered, defer: false
        )
        window.title = "AgentScope"
        window.toolbar = main.toolbar.toolbar
        window.toolbarStyle = .unified
        window.titlebarSeparatorStyle = .none
        window.backgroundColor = NSColor(name: nil) { NSColor(cgColor: ($0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? Theme.dark : .light)[.background])! }
        window.addTitlebarAccessoryViewController(main.filterBar)
        window.minSize = NSSize(width: 900, height: 560)
        window.contentView = main
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.center()
        if picture?.isDemo != true { window.setFrameAutosaveName("AgentScopeMain") }
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(main.table)
        if picture == nil { status = StatusMenu { [weak self] in self?.showWindow(owner: $0) } }
        feed = Feed(monitor: Monitor(source: .socket(SamplerSocket.path)), interval: Self.secondsInView) { [weak self, main] result in
            main.receive(result)
            if case let .success(snapshot) = result { self?.status?.receive(snapshot) }
        }
        if picture?.isDemo != true { feed.start() }
        NSApp.activate()
        picture?.take(of: main)
    }

    /// Closing the window leaves the menu bar icon watching.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func windowWillClose(_ notification: Notification) { NSApp.setActivationPolicy(.accessory) }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showWindow(owner: nil)
        return false
    }

    private func showWindow(owner: String?) {
        NSApp.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let owner { main.tableDidOpenOwner(owner) }
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        let visible = window.occlusionState.contains(.visible)
        main.setVisible(visible)
        feed?.interval = visible ? Self.secondsInView : Self.secondsInBackground
    }

    private static func menu() -> NSMenu {
        let menu = NSMenu()
        let add = { (title: String, items: [(String, Selector, String)]) in
            let submenu = NSMenu(title: title)
            for (name, action, key) in items { submenu.addItem(withTitle: name, action: action, keyEquivalent: key) }
            menu.addItem(withTitle: title, action: nil, keyEquivalent: "").submenu = submenu
        }
        add("AgentScope", [
            ("About AgentScope", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), ""),
            ("Hide AgentScope", #selector(NSApplication.hide(_:)), "h"), ("Quit AgentScope", #selector(NSApplication.terminate(_:)), "q"),
        ])
        add("Edit", [
            ("Cut", #selector(NSText.cut(_:)), "x"), ("Copy", #selector(NSText.copy(_:)), "c"), ("Paste", #selector(NSText.paste(_:)), "v"),
            ("Select All", #selector(NSText.selectAll(_:)), "a"), ("Find", #selector(MainView.performFindPanelAction(_:)), "f"),
        ])
        add("Window", [("Close", #selector(NSWindow.performClose(_:)), "w"), ("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), ("Zoom", #selector(NSWindow.performZoom(_:)), "")])
        return menu
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
