import AppKit
import Engine
import ProcessList

/// What can be done to a process, a container or an owner.
enum Actions {
    private final class Item: NSMenuItem {
        private let run: () -> Void

        init(_ title: String, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(runAction), keyEquivalent: "")
            target = self
        }

        @available(*, unavailable)
        required init(coder: NSCoder) { fatalError("not used") }

        @objc private func runAction() { run() }
    }

    static func menu(for proc: Proc, owner: Group?, showOwner: @escaping (String) -> Void) -> NSMenu {
        let menu = NSMenu()
        if proc.killable {
            menu.addItem(Item("Quit") { signal([proc], SIGTERM) })
            menu.addItem(Item("Force Quit") { signal([proc], SIGKILL) })
            menu.addItem(.separator())
        }
        if let container = proc.containerId {
            menu.addItem(Item("Stop Container") { stopContainer(container, name: proc.name) })
            menu.addItem(.separator())
        }
        addChat(owner, to: menu)
        menu.addItem(Item("Show Everything From This Owner") { showOwner(proc.groupId) })
        if let cwd = proc.cwd { menu.addItem(Item("Show Folder in Finder") { reveal(cwd) }) }
        menu.addItem(Item(proc.containerId == nil ? "Copy Command" : "Copy Image Name") { copy(proc.command.isEmpty ? proc.name : proc.command) })
        if proc.containerId == nil { menu.addItem(Item("Copy PID \(proc.pid)") { copy(String(proc.pid)) }) }
        return menu
    }

    static func menu(for owner: Group, processes: [Proc], showOwner: @escaping (String) -> Void) -> NSMenu {
        let menu = NSMenu()
        // Stopping an agent's commands leaves the agent itself and its helpers running.
        let stoppable = processes.filter { $0.killable && (owner.kind == .agent ? $0.isCommand : true) }
        if !stoppable.isEmpty {
            let title = owner.kind == .agent ? "Stop \(stoppable.count) Command\(stoppable.count == 1 ? "" : "s")" : "Quit All"
            menu.addItem(Item(title) { signal(stoppable, SIGTERM) })
            menu.addItem(.separator())
        }
        addChat(owner, to: menu)
        menu.addItem(Item("Show Its Processes") { showOwner(owner.id) })
        if let folder = owner.folder { menu.addItem(Item("Show Folder in Finder") { reveal(folder) }) }
        if let branch = owner.agent?.branch { menu.addItem(Item("Copy Branch") { copy(branch) }) }
        return menu
    }

    private static func addChat(_ owner: Group?, to menu: NSMenu) {
        guard let link = owner?.chat?.link.flatMap(URL.init(string:)) else { return }
        menu.addItem(Item("Open Chat in Conductor") { NSWorkspace.shared.open(link) })
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    static func reveal(_ folder: String) {
        guard NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: folder) else { return report("That folder no longer exists", folder) }
    }

    private static func signal(_ processes: [Proc], _ number: Int32) {
        // Guards against kill(0) and negative ids, which signal whole process groups.
        let failures = processes.filter { $0.pid > 1 }.compactMap { proc -> String? in
            // A process that has already gone is what was asked for.
            kill(proc.pid, number) == 0 || errno == ESRCH ? nil : "\(proc.displayName) (\(proc.pid)): \(String(cString: strerror(errno)))"
        }
        if !failures.isEmpty { report("Could not quit", failures.joined(separator: "\n")) }
    }

    private static func stopContainer(_ id: String, name: String) {
        DispatchQueue.global().async {
            do {
                try ContainerStore.stop(id: id)
            } catch {
                DispatchQueue.main.async { report("Could not stop \(name)", "\(error)") }
            }
        }
    }

    private static func report(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = detail
        alert.runModal()
    }
}
