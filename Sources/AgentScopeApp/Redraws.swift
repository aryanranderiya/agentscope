import AppKit
import CoreMedia
import ScreenCaptureKit

/// `AgentScope --redraws report.txt [seconds]`: which windows keep changing the screen, which is what keeps WindowServer busy. Then quits.
///
/// Reads only where the screen changed and which window is in front there; no picture is kept.
final class Redraws: NSObject, SCStreamOutput {
    private struct Tally {
        var frames = 0
        var area = 0.0
    }

    private final class Screen: NSObject {
        let name: String, frame: CGRect
        var frames = 0

        init(name: String, frame: CGRect) {
            self.name = name
            self.frame = frame
        }
    }

    private let path: String
    private let seconds: Double
    private let queue = DispatchQueue(label: "agentscope.redraws")
    private var screens: [ObjectIdentifier: Screen] = [:]
    private var windows: [String: Tally] = [:]

    init?(arguments: [String]) {
        guard let index = arguments.firstIndex(of: "--redraws"), index + 1 < arguments.count else { return nil }
        path = arguments[index + 1]
        seconds = index + 2 < arguments.count ? Double(arguments[index + 2]) ?? 15 : 15
    }

    func run() {
        Task { @MainActor in
            let report: String
            do { report = try await measure() } catch { report = "could not watch the screen: \(error)\n" }
            FileManager.default.createFile(atPath: path, contents: Data(report.utf8))
            NSApp.terminate(nil)
        }
    }

    private func measure() async throws -> String {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        var streams: [SCStream] = []
        for display in content.displays {
            let configuration = SCStreamConfiguration()
            configuration.width = display.width
            configuration.height = display.height
            configuration.minimumFrameInterval = CMTime(value: 1, timescale: 120)
            configuration.showsCursor = false
            let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: configuration, delegate: nil)
            queue.sync { screens[ObjectIdentifier(stream)] = Screen(name: "\(display.width)x\(display.height)", frame: display.frame) }
            try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
            streams.append(stream)
        }
        try await Task.sleep(for: .seconds(seconds))
        for stream in streams { try await stream.stopCapture() }
        return queue.sync {
            let lines = screens.values.map { "screen \($0.name): changed \(rate($0.frames)) times a second" }
                + windows.sorted { $0.value.frames > $1.value.frames }.map { "\(rate($0.value.frames))/s\t\(Int($0.value.area / seconds / 1000))k points/s\t\($0.key)" }
            return lines.joined(separator: "\n") + "\n"
        }
    }

    private func rate(_ count: Int) -> String { String(format: "%.1f", Double(count) / seconds) }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard let screen = screens[ObjectIdentifier(stream)],
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              info[.status] as? Int == SCFrameStatus.complete.rawValue,
              let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        else { return }
        screen.frames += 1
        let front = list.compactMap { window -> (name: String, frame: CGRect)? in
            guard window[kCGWindowAlpha as String] as? Double ?? 1 > 0.02, let bounds = window[kCGWindowBounds as String] as! CFDictionary?,
                  let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
            return (window[kCGWindowOwnerName as String] as? String ?? "unknown", frame)
        }
        var changed: [String: Double] = [:]
        for case let rect as NSDictionary in info[.dirtyRects] as? [Any] ?? [] {
            guard let dirty = CGRect(dictionaryRepresentation: rect) else { continue }
            let middle = CGPoint(x: screen.frame.minX + dirty.midX, y: screen.frame.minY + dirty.midY)
            changed[front.first { $0.frame.contains(middle) }?.name ?? "desktop", default: 0] += dirty.width * dirty.height
        }
        for (name, area) in changed {
            windows[name, default: Tally()].frames += 1
            windows[name]!.area += area
        }
    }
}
