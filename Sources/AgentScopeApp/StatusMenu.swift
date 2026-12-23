import AppKit
import Engine
import ProcessList
import UserNotifications

/// The menu bar icon: quiet while all is well, orange when the Mac is thrashing, with the chats behind it one click away.
final class StatusMenu: NSObject, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private static let shownOwners = 5
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let icons = Icons()
    private var watch = MemoryWatch()
    private var snapshot: Snapshot?
    /// Opens the window, showing only this owner when there is one.
    private let open: (String?) -> Void

    init(open: @escaping (String?) -> Void) {
        self.open = open
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        show(.fine)
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert]) { _, error in
            if let error { FileHandle.standardError.write(Data("warnings will only show in the menu bar: \(error)\n".utf8)) }
        }
    }

    func receive(_ snapshot: Snapshot) {
        self.snapshot = snapshot
        let before = watch.state
        if watch.add(snapshot) { warn(snapshot) }
        if watch.state != before { show(watch.state) }
    }

    private func show(_ state: MemoryWatch.State) {
        let (symbol, text) = switch state {
        case .fine: ("memorychip", "Memory is fine")
        case .tight: ("memorychip.fill", "Memory is tight")
        case .thrashing: ("exclamationmark.triangle.fill", "Memory is thrashing")
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: text)!
        item.button?.image = state == .thrashing ? image.withSymbolConfiguration(.init(paletteColors: [.systemOrange])) : image
        item.button?.toolTip = "AgentScope: \(text.lowercased())"
    }

    private func warn(_ snapshot: Snapshot) {
        let content = UNMutableNotificationContent()
        content.title = "Your Mac is short of memory"
        content.body = MemoryWatch.advice(snapshot)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "memory", content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        await MainActor.run { open(nil) }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner] }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard let snapshot else {
            menu.addItem(withTitle: "Reading processes", action: nil, keyEquivalent: "")
            return addFooter(to: menu)
        }
        let memory = snapshot.system.memory
        let state = switch watch.state {
        case .fine: "Memory is fine"
        case .tight: "Memory is tight"
        case .thrashing: "Memory is thrashing: \(Format.rate(watch.churn)) packed and unpacked"
        }
        menu.addItem(withTitle: state, action: nil, keyEquivalent: "")
        let asked = snapshot.processes.reduce(UInt64(0)) { $0 + $1.memoryBytes }
        menu.addItem(withTitle: "\(Format.bytes(asked)) asked for, \(Format.bytes(memory.physicalBytes)) in this Mac", action: nil, keyEquivalent: "")

        let quiet = snapshot.groups.filter { $0.quietFor(now: snapshot.takenAt) != nil }
        add("Quiet chats", quiet, to: menu) { "quiet \(Format.duration($0.quietFor(now: snapshot.takenAt) ?? 0))" }
        let busy = snapshot.groups.filter { $0.quietFor(now: snapshot.takenAt) == nil }
        add("Using the most", busy, to: menu) { "\(Format.decimal($0.cpuPct, 1))% CPU" }
        addFooter(to: menu)
    }

    private func add(_ title: String, _ owners: [Group], to menu: NSMenu, note: (Group) -> String) {
        guard !owners.isEmpty else { return }
        menu.addItem(.separator())
        menu.addItem(.sectionHeader(title: title))
        for owner in owners.sorted(by: { $0.memoryBytes > $1.memoryBytes }).prefix(Self.shownOwners) {
            let item = NSMenuItem(title: owner.title, action: #selector(openOwner), keyEquivalent: "")
            item.target = self
            item.representedObject = owner.id
            item.subtitle = "\(Format.bytes(owner.memoryBytes)), \(note(owner))"
            item.image = icons.menuImage(owner.icon)
            menu.addItem(item)
        }
    }

    private func addFooter(to menu: NSMenu) {
        menu.addItem(.separator())
        let show = NSMenuItem(title: "Open AgentScope", action: #selector(openWindow), keyEquivalent: "")
        show.target = self
        menu.addItem(show)
        menu.addItem(withTitle: "Quit AgentScope", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
    }

    @objc private func openOwner(_ sender: NSMenuItem) { open(sender.representedObject as? String) }
    @objc private func openWindow() { open(nil) }
}
