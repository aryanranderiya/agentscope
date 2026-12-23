import AppKit
import ScreenCaptureKit

/// Captures one app's main window as PNG, for comparing AgentScope against Activity Monitor.
/// Needs Screen Recording permission for the process that runs it (the AgentScope app).
public enum WindowCapture {
    /// Only these apps may be captured; anything else on screen stays private.
    public static let allowedApps: Set<String> = ["Activity Monitor", "AgentScope"]

    public enum Failure: Error, CustomStringConvertible {
        case notAllowed(String)
        case noPermission
        case noWindow(String)
        case encode

        public var description: String {
            switch self {
            case let .notAllowed(app): "capturing \(app) is not allowed"
            case .noPermission: "Screen Recording permission is off for AgentScope; allow it in System Settings, then retry"
            case let .noWindow(app): "\(app) has no window open"
            case .encode: "could not encode the capture as PNG"
            }
        }
    }

    public static func png(app: String) async throws -> Data {
        guard allowedApps.contains(app) else { throw Failure.notAllowed(app) }
        guard CGPreflightScreenCaptureAccess() else {
            CGRequestScreenCaptureAccess()
            throw Failure.noPermission
        }
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        let window = content.windows
            .filter { $0.owningApplication?.applicationName == app && $0.windowLayer == 0 && $0.frame.width > 200 }
            .max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let window else { throw Failure.noWindow(app) }
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let scale = CGFloat(filter.pointPixelScale)
        let configuration = SCStreamConfiguration()
        configuration.width = Int(window.frame.width * scale)
        configuration.height = Int(window.frame.height * scale)
        configuration.showsCursor = false
        configuration.ignoreShadowsSingleWindow = true
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)
        guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { throw Failure.encode }
        return data
    }
}
