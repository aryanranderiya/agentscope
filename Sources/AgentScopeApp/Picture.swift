import AppKit
import Engine
import ProcessList
import ScreenCaptureKit

/// `AgentScope --picture out.png [owners|breakdown] [memory|energy|disk] [agents|apps|system] [open] [narrow] [light] [scroll] [front] [demo]`: saves the window as a picture, then quits.
///
/// `demo` shows a made-up Mac, for pictures others will see. Prints how long a frame takes to draw. With Screen Recording allowed the picture is the whole window; without it, the list and footer.
struct Picture {
    private let path: String
    private let options: Set<String>

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--picture"), index + 1 < arguments.count else { return nil }
        path = arguments[index + 1]
        options = Set(arguments[(index + 2)...])
    }

    var isDemo: Bool { options.contains("demo") }

    func take(of main: MainView) {
        if isDemo {
            // The sharpest screen, at the size the README shows.
            let screen = NSScreen.screens.max { $0.backingScaleFactor < $1.backingScaleFactor }!
            main.window!.setFrame(NSRect(x: screen.frame.midX - 600, y: screen.frame.midY - 380, width: 1200, height: 760), display: true)
            (0..<5).forEach { _ in main.receive(.success(Demo.snapshot())) }
        }
        if options.contains("light") { NSApp.appearance = NSAppearance(named: .aqua) }
        main.change { state in
            if options.contains("owners") { state.view = .owners }
            if options.contains("breakdown") { state.view = .breakdown }
            if let metric = Metric.allCases.first(where: { options.contains($0.rawValue.lowercased()) }) { state.metric = metric }
            if let scope = Scope.allCases.first(where: { options.contains($0.rawValue.lowercased()) }) { state.scope = scope }
            state.sort = .standard(for: state.metric, in: state.view)
        }
        waitForReadings(main)
    }

    /// The first reading has no rates yet, so this waits for a few.
    private func waitForReadings(_ main: MainView) {
        guard main.readings >= 5 else {
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { waitForReadings(main) }
        }
        // A covered window stops updating, and this one may well be covered.
        main.setVisible(true)
        if options.contains("open") || options.contains("narrow"), let first = main.table.content.rows.lazy.compactMap(\.selection).first {
            if options.contains("open") {
                main.tableDidToggle(first)
                main.tableDidSelect(first)
            }
            if options.contains("narrow"), let id = main.ownerId(of: first) { main.tableDidOpenOwner(id) }
        }
        if options.contains("scroll") { main.table.scrollPages(3) }
        saveOnceInFront(main, triesLeft: options.contains("front") ? 10 : 0)
    }

    /// Controls are greyed out unless the app is in front, and macOS may take a few requests to allow that.
    private func saveOnceInFront(_ main: MainView, triesLeft: Int) {
        if triesLeft > 0, !NSApp.isActive {
            NSApp.activate(ignoringOtherApps: true)
            return DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { saveOnceInFront(main, triesLeft: triesLeft - 1) }
        }
        // Lets the window server show the last change.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { save(main) }
    }

    private func save(_ main: MainView) {
        let content = drawContent(main)
        Task { @MainActor in
            do {
                let image = CGPreflightScreenCaptureAccess() ? try await window(main.window!) : content
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
            } catch {
                print("could not save \(path): \(error)")
            }
            NSApp.terminate(nil)
        }
    }

    @MainActor private func window(_ window: NSWindow) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let own = content.windows.first { $0.windowID == CGWindowID(window.windowNumber) }!
        let configuration = SCStreamConfiguration()
        configuration.width = Int(own.frame.width * window.backingScaleFactor)
        configuration.height = Int(own.frame.height * window.backingScaleFactor)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        return try await SCScreenshotManager.captureImage(contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: configuration)
    }

    private func drawContent(_ main: MainView) -> CGImage {
        let scale = main.window?.backingScaleFactor ?? 2, size = main.bounds.size
        let context = CGContext(
            data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.translateBy(x: 0, y: size.height * scale)
        context.scaleBy(x: scale, y: -scale)
        for view in [main.table, main.footer] as [SurfaceView] {
            context.saveGState()
            context.translateBy(x: view.frame.minX, y: view.frame.minY)
            context.clip(to: view.bounds)
            let started = CACurrentMediaTime(), frames = 20
            for _ in 0..<frames {
                view.painter.begin(context, theme: options.contains("light") ? .light : .dark, scale: scale)
                view.paint()
                view.painter.end()
            }
            print("\(type(of: view)): \(Format.decimal((CACurrentMediaTime() - started) / Double(frames) * 1000, 2)) ms a frame")
            context.restoreGState()
        }
        return context.makeImage()!
    }
}
