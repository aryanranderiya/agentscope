import AppKit
import Engine
import SamplerCore

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let main = MainView()
    private var window: NSWindow!
    private var feed: Feed!
    private let redraws = Redraws(arguments: CommandLine.arguments)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let redraws { return redraws.run() }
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
        window.center()
        window.setFrameAutosaveName("AgentScopeMain")
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(main.table)
        feed = Feed(monitor: Monitor(source: .socket(SamplerSocket.path)), interval: 2) { [main] in main.receive($0) }
        feed.start()
        NSApp.activate()
        if let picture = Picture(arguments: CommandLine.arguments) { picture.take(of: main) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func windowDidChangeOcclusionState(_ notification: Notification) { main.setVisible(window.occlusionState.contains(.visible)) }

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
