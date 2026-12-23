import AppKit
import Engine
import SamplerCore
import WebKit

/// The app: runs the engine in-process and shows the UI in a window whose toolbar is the web UI's own.
final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private static let port: UInt16 = 7878
    private var window: NSWindow!
    private var server: Server!

    func applicationDidFinishLaunching(_ notification: Notification) {
        let ui = Bundle.main.resourceURL!.appendingPathComponent("ui").path
        server = Server(monitor: Monitor(source: .socket(SamplerSocket.path)), uiRoot: ui, interval: 2)
        do {
            try server.start(port: Self.port)
        } catch {
            fatal("AgentScope could not start its engine on port \(Self.port): \(error)")
        }

        let configuration = WKWebViewConfiguration()
        configuration.userContentController.add(self, name: "window")
        configuration.userContentController.addUserScript(WKUserScript(
            source: "document.documentElement.classList.add('native')",
            injectionTime: .atDocumentStart, forMainFrameOnly: true
        ))
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.setValue(false, forKey: "drawsBackground")
        webView.navigationDelegate = self

        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1280, height: 820),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false
        )
        window.title = "AgentScope"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 900, height: 560)
        window.contentView = webView
        window.setFrameAutosaveName("AgentScopeMain")
        window.center()
        window.makeKeyAndOrderFront(nil)
        placeTrafficLights()
        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification, NSWindow.didExitFullScreenNotification] {
            NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in self?.placeTrafficLights() }
        }
        webView.load(URLRequest(url: URL(string: "http://127.0.0.1:\(Self.port)/")!))
        NSApp.activate()
    }

    /// Centre the window buttons in the web toolbar's height instead of the default 28 pt title bar.
    private static let toolbarHeight: CGFloat = 52
    private static let buttonInset: CGFloat = 20

    private func placeTrafficLights() {
        let kinds: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let buttons = kinds.compactMap { window.standardWindowButton($0) }
        guard let first = buttons.first, let container = first.superview?.superview else { return }
        var frame = container.frame
        frame.size.height = Self.toolbarHeight
        frame.origin.y = window.frame.height - Self.toolbarHeight
        container.frame = frame
        let spacing = buttons.count > 1 ? buttons[1].frame.minX - first.frame.minX : 20
        for (index, button) in buttons.enumerated() {
            button.setFrameOrigin(NSPoint(
                x: Self.buttonInset + CGFloat(index) * spacing,
                y: (Self.toolbarHeight - button.frame.height) / 2
            ))
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// The web toolbar asks the window to start a drag or to zoom, as a native title bar would.
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        switch message.body as? String {
        case "drag":
            if let event = NSApp.currentEvent { window.performDrag(with: event) }
        case "zoom":
            window.zoom(nil)
        default:
            break
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fatal("AgentScope could not load its UI: \(error.localizedDescription)")
    }

    private func fatal(_ message: String) -> Never {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
        exit(1)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
